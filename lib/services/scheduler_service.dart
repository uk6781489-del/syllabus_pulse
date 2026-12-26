import '../data/database.dart';
import '../models/schedule_settings.dart';
import 'date_utils.dart';

class ScheduleResult {
  final Map<int, DateTime?> assignments;
  final bool isScheduleOverloaded;
  final double requiredDailyNew;

  const ScheduleResult({
    required this.assignments,
    required this.isScheduleOverloaded,
    required this.requiredDailyNew,
  });
}

class TriageOutcome {
  final int status;
  final int revisionStage;
  final DateTime? assignedDate;
  final DateTime? completedAt;
  final bool shouldRecalculateFromTomorrow;

  const TriageOutcome({
    required this.status,
    required this.revisionStage,
    required this.assignedDate,
    required this.completedAt,
    required this.shouldRecalculateFromTomorrow,
  });
}

/// Pure Dart backward-scheduling & spaced-repetition engine.
/// Panic Mode is handled strictly at the query layer (not by clearing dates).
class SchedulerService {
  const SchedulerService();

  DateTime clampToBeforeExam(
    DateTime target,
    DateTime examDate,
    DateTime referenceToday,
  ) {
    final normalizedTarget = DateUtils.normalize(target);
    final normalizedExam = DateUtils.normalize(examDate);
    final latestReview = normalizedExam.subtract(const Duration(days: 1));
    final normalizedRef = DateUtils.normalize(referenceToday);

    if (latestReview.isBefore(normalizedRef)) {
      return normalizedRef;
    }
    if (normalizedTarget.isAfter(latestReview)) {
      return latestReview;
    }
    if (normalizedTarget.isBefore(normalizedRef)) {
      return normalizedRef;
    }
    return normalizedTarget;
  }

  ScheduleResult recalculateSchedule({
    required List<Topic> allTopics,
    required ScheduleSettings settings,
    required DateTime startDate,
  }) {
    final start = DateUtils.normalize(startDate);
    final exam = DateUtils.normalize(settings.examDate);
    final assignments = <int, DateTime?>{};

    final unfinished = allTopics.where((t) => t.status != 2).toList();
    if (unfinished.isEmpty) {
      return const ScheduleResult(
        assignments: {},
        isScheduleOverloaded: false,
        requiredDailyNew: 0,
      );
    }

    final reviews = <Topic>[];
    final newOrPartial = <Topic>[];

    for (final topic in unfinished) {
      if (topic.revisionStage > 0) {
        reviews.add(topic);
      } else {
        // Leave existing dates on Low-Yield topics untouched; query hides them.
        if (settings.panicMode && topic.yieldLevel == 3) {
          continue;
        }
        newOrPartial.add(topic);
      }
    }

    // Roll overdue reviews forward to start; clamp past exam boundary.
    for (final review in reviews) {
      final current = review.assignedDayEpoch == null
          ? start
          : DateUtils.fromEpochDay(review.assignedDayEpoch!);
      final rolled = current.isBefore(start) ? start : current;
      assignments[review.id] = clampToBeforeExam(rolled, exam, start);
    }

    // Sort New/Partial: Partial first, then yield ascending, then id ascending.
    newOrPartial.sort((a, b) {
      final aPartial = a.status == 1 ? 0 : 1;
      final bPartial = b.status == 1 ? 0 : 1;
      if (aPartial != bPartial) return aPartial.compareTo(bPartial);

      final yieldCmp = a.yieldLevel.compareTo(b.yieldLevel);
      if (yieldCmp != 0) return yieldCmp;

      return a.id.compareTo(b.id);
    });

    if (newOrPartial.isEmpty) {
      return ScheduleResult(
        assignments: assignments,
        isScheduleOverloaded: false,
        requiredDailyNew: 0,
      );
    }

    // Reserve final revisionBufferPercent of days strictly for revision.
    final totalDays = exam.difference(start).inDays;
    final bufferDays = totalDays > 0
        ? (totalDays * settings.revisionBufferPercent).round()
        : 0;
    final rawDeadline = exam.subtract(Duration(days: bufferDays));
    final newTopicDeadline = rawDeadline.isBefore(start) ? start : rawDeadline;

    final activeDays = <DateTime>[];
    var cursor = start;
    while (!cursor.isAfter(newTopicDeadline)) {
      final isCatchUp = settings.catchUpWeekday != 0 &&
          cursor.weekday == settings.catchUpWeekday;
      if (!isCatchUp) {
        activeDays.add(cursor);
      }
      cursor = cursor.add(const Duration(days: 1));
    }

    if (activeDays.isEmpty) {
      activeDays.add(start);
    }

    final requiredDailyNew = newOrPartial.length / activeDays.length;
    final cap = settings.dailyNewTopicCap < 1 ? 1 : settings.dailyNewTopicCap;
    var topicIndex = 0;

    for (final day in activeDays) {
      for (var slot = 0;
          slot < cap && topicIndex < newOrPartial.length;
          slot++) {
        assignments[newOrPartial[topicIndex].id] = day;
        topicIndex++;
      }
      if (topicIndex >= newOrPartial.length) break;
    }

    var isOverloaded = false;
    if (topicIndex < newOrPartial.length) {
      isOverloaded = true;
      var roundRobin = 0;
      while (topicIndex < newOrPartial.length) {
        final day = activeDays[roundRobin % activeDays.length];
        assignments[newOrPartial[topicIndex].id] = day;
        topicIndex++;
        roundRobin++;
      }
    }

    return ScheduleResult(
      assignments: assignments,
      isScheduleOverloaded: isOverloaded,
      requiredDailyNew: requiredDailyNew,
    );
  }

  TriageOutcome doneOutcome({
    required Topic topic,
    required DateTime today,
    required DateTime examDate,
    required List<int> intervals,
    DateTime? now,
  }) {
    final normalizedToday = DateUtils.normalize(today);
    final timestamp = now ?? DateTime.now();

    final i0 = intervals.isNotEmpty ? intervals[0] : 3;
    final i1 = intervals.length > 1 ? intervals[1] : 7;
    final i2 = intervals.length > 2 ? intervals[2] : 21;

    if (topic.revisionStage == 0) {
      return TriageOutcome(
        status: 0,
        revisionStage: 1,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(Duration(days: i0)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else if (topic.revisionStage == 1) {
      return TriageOutcome(
        status: 0,
        revisionStage: 2,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(Duration(days: i1)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else if (topic.revisionStage == 2) {
      return TriageOutcome(
        status: 0,
        revisionStage: 3,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(Duration(days: i2)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else {
      return TriageOutcome(
        status: 2,
        revisionStage: topic.revisionStage,
        assignedDate: null,
        completedAt: timestamp,
        shouldRecalculateFromTomorrow: false,
      );
    }
  }

  TriageOutcome partialOutcome({
    required Topic topic,
    required DateTime today,
  }) {
    final tomorrow = DateUtils.normalize(today).add(const Duration(days: 1));
    return TriageOutcome(
      status: 1,
      revisionStage: topic.revisionStage,
      assignedDate: tomorrow,
      completedAt: null,
      shouldRecalculateFromTomorrow: true,
    );
  }

  TriageOutcome carryOverOutcome({required Topic topic}) {
    return TriageOutcome(
      status: 0,
      revisionStage: topic.revisionStage,
      assignedDate: null,
      completedAt: null,
      shouldRecalculateFromTomorrow: true,
    );
  }
}
