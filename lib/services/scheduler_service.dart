import '../data/database.dart';
import '../models/schedule_settings.dart';

/// Output of a schedule recalculation pass.
class ScheduleResult {
  /// Map of topicId -> new normalized assignedDate (or null when hidden/skipped).
  final Map<int, DateTime?> assignments;

  /// True when remaining new/partial topics exceed dailyNewTopicCap across
  /// all active days before the revision buffer window.
  final bool isScheduleOverloaded;

  const ScheduleResult({
    required this.assignments,
    required this.isScheduleOverloaded,
  });
}

/// Output of a single end-of-day triage action.
class TriageUpdate {
  final int status;
  final int revisionStage;
  final DateTime? assignedDate;
  final DateTime? completedAt;
  final bool shouldRecalculateFromTomorrow;

  const TriageUpdate({
    required this.status,
    required this.revisionStage,
    required this.assignedDate,
    required this.completedAt,
    required this.shouldRecalculateFromTomorrow,
  });
}

/// Pure Dart backward-scheduling & spaced-repetition engine.
class SchedulerService {
  const SchedulerService();

  /// Normalizes any DateTime to YYYY-MM-DD 00:00:00 local time.
  static DateTime normalizeDate(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);

  /// Clamps a target review date so it never exceeds examDate - 1 day
  /// (when examDate is at least one day ahead).
  DateTime clampToBeforeExam(
    DateTime target,
    DateTime examDate,
    DateTime referenceToday,
  ) {
    final normalizedTarget = normalizeDate(target);
    final normalizedExam = normalizeDate(examDate);
    final latestReview = normalizedExam.subtract(const Duration(days: 1));
    final normalizedRef = normalizeDate(referenceToday);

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

  /// Backward-schedules all unfinished topics starting from [startDate].
  ScheduleResult recalculateSchedule({
    required List<Topic> allTopics,
    required ScheduleSettings settings,
    required DateTime startDate,
  }) {
    final start = normalizeDate(startDate);
    final exam = normalizeDate(settings.examDate);
    final assignments = <int, DateTime?>{};

    final unfinished = allTopics.where((t) => t.status != 2).toList();
    if (unfinished.isEmpty) {
      return const ScheduleResult(
        assignments: {},
        isScheduleOverloaded: false,
      );
    }

    // 1. Separate Scheduled Reviews vs. New/Partial topics.
    final reviews = <Topic>[];
    final newOrPartial = <Topic>[];

    for (final topic in unfinished) {
      if (topic.revisionStage > 0) {
        reviews.add(topic);
      } else {
        if (settings.panicMode && topic.yieldLevel == 3) {
          // Temporarily hide/skip Low-Yield topics in Panic Mode.
          assignments[topic.id] = null;
          continue;
        }
        newOrPartial.add(topic);
      }
    }

    // Keep spaced-repetition target dates; roll any past date forward to start.
    for (final review in reviews) {
      final current = review.assignedDate == null
          ? start
          : normalizeDate(review.assignedDate!);
      final rolled = current.isBefore(start) ? start : current;
      assignments[review.id] = clampToBeforeExam(rolled, exam, start);
    }

    // Sort New/Partial: Partial (status == 1) first, then yieldLevel asc, then id asc.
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
      );
    }

    // 2. Reserve the final revisionBufferPercent of days strictly for revision.
    final totalDays = exam.difference(start).inDays;
    final bufferDays = totalDays > 0
        ? (totalDays * settings.revisionBufferPercent).round()
        : 0;
    final rawDeadline = exam.subtract(Duration(days: bufferDays));
    final newTopicDeadline = rawDeadline.isBefore(start) ? start : rawDeadline;

    // 3. Collect all valid active study days between start and newTopicDeadline,
    // excluding catchUpWeekday.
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

    // Fallback: guarantee at least one study day even if deadline falls on catch-up day.
    if (activeDays.isEmpty) {
      activeDays.add(start);
    }

    // 4. Distribute up to dailyNewTopicCap per active day.
    final cap = settings.dailyNewTopicCap < 1 ? 1 : settings.dailyNewTopicCap;
    var topicIndex = 0;

    for (final day in activeDays) {
      for (var slot = 0; slot < cap && topicIndex < newOrPartial.length; slot++) {
        assignments[newOrPartial[topicIndex].id] = day;
        topicIndex++;
      }
      if (topicIndex >= newOrPartial.length) break;
    }

    // If topics remain, evenly distribute them across active days rather than
    // spilling into the revision buffer.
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
    );
  }

  /// Triage Rule: Done -> advance spaced-repetition stage or Master.
  TriageUpdate markTopicDone({
    required Topic topic,
    required DateTime today,
    required DateTime examDate,
    DateTime? now,
  }) {
    final normalizedToday = normalizeDate(today);
    final timestamp = now ?? DateTime.now();

    if (topic.revisionStage == 0) {
      return TriageUpdate(
        status: 0,
        revisionStage: 1,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(const Duration(days: 3)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else if (topic.revisionStage == 1) {
      return TriageUpdate(
        status: 0,
        revisionStage: 2,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(const Duration(days: 7)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else if (topic.revisionStage == 2) {
      return TriageUpdate(
        status: 0,
        revisionStage: 3,
        assignedDate: clampToBeforeExam(
          normalizedToday.add(const Duration(days: 21)),
          examDate,
          normalizedToday,
        ),
        completedAt: null,
        shouldRecalculateFromTomorrow: false,
      );
    } else {
      return TriageUpdate(
        status: 2,
        revisionStage: topic.revisionStage,
        assignedDate: null,
        completedAt: timestamp,
        shouldRecalculateFromTomorrow: false,
      );
    }
  }

  /// Triage Rule: Partial -> status 1, assignedDate = tomorrow, rebalance.
  TriageUpdate markTopicPartial({
    required Topic topic,
    required DateTime today,
  }) {
    final tomorrow = normalizeDate(today).add(const Duration(days: 1));
    return TriageUpdate(
      status: 1,
      revisionStage: topic.revisionStage,
      assignedDate: tomorrow,
      completedAt: null,
      shouldRecalculateFromTomorrow: true,
    );
  }

  /// Triage Rule: Carry Over / Missed -> status 0, clear assignedDate, rebalance.
  TriageUpdate carryOverTopic({
    required Topic topic,
  }) {
    return TriageUpdate(
      status: 0,
      revisionStage: topic.revisionStage,
      assignedDate: null,
      completedAt: null,
      shouldRecalculateFromTomorrow: true,
    );
  }
}
