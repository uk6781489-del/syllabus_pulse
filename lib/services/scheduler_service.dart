import '../data/database.dart';
import '../models/schedule_settings.dart';

/// Output of a schedule recalculation pass.
class ScheduleResult {
  /// Map of topicId -> new normalized assignedDate (or null when hidden/skipped).
  final Map<int, DateTime?> assignments;

  /// True when remaining new/partial topics exceed dailyNewTopicCap across
  /// all active days before the revision buffer window.
  final bool isScheduleOverloaded;

  /// True when spaced-repetition reviews overflowed dailyReviewCap on one or
  /// more days and had to be staggered forward.
  final bool hasReviewOverflow;

  const ScheduleResult({
    required this.assignments,
    required this.isScheduleOverloaded,
    this.hasReviewOverflow = false,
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

  /// Returns the first active study day on or after [candidate] that avoids
  /// [catchUpWeekday] (when non-zero), clamped to before [examDate].
  DateTime nextActiveStudyDay({
    required DateTime candidate,
    required ScheduleSettings settings,
  }) {
    final normalized = normalizeDate(candidate);
    final exam = normalizeDate(settings.examDate);
    final latestDay = exam.subtract(const Duration(days: 1));

    var cursor = normalized;
    for (var i = 0; i < 7; i++) {
      final isCatchUp = settings.catchUpWeekday != 0 &&
          cursor.weekday == settings.catchUpWeekday;
      if (!isCatchUp) {
        return cursor.isAfter(latestDay) && !latestDay.isBefore(normalized)
            ? latestDay
            : cursor;
      }
      cursor = cursor.add(const Duration(days: 1));
    }
    return normalized;
  }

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
        hasReviewOverflow: false,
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
          assignments[topic.id] = null;
          continue;
        }
        newOrPartial.add(topic);
      }
    }

    // Enforce dailyReviewCap across reviews while honoring target dates.
    final reviewCap = settings.dailyReviewCap < 1 ? 1 : settings.dailyReviewCap;
    final latestReviewDay = exam.subtract(const Duration(days: 1)).isBefore(start)
        ? start
        : exam.subtract(const Duration(days: 1));

    reviews.sort((a, b) {
      final aDate = a.assignedDate == null ? start : normalizeDate(a.assignedDate!);
      final bDate = b.assignedDate == null ? start : normalizeDate(b.assignedDate!);
      final aRolled = aDate.isBefore(start) ? start : aDate;
      final bRolled = bDate.isBefore(start) ? start : bDate;
      final dateCmp = aRolled.compareTo(bRolled);
      if (dateCmp != 0) return dateCmp;

      // Higher revision stage and higher yield get the earlier slot.
      final stageCmp = b.revisionStage.compareTo(a.revisionStage);
      if (stageCmp != 0) return stageCmp;

      final yieldCmp = a.yieldLevel.compareTo(b.yieldLevel);
      if (yieldCmp != 0) return yieldCmp;

      return a.id.compareTo(b.id);
    });

    final reviewLoadByDay = <DateTime, int>{};
    var hasReviewOverflow = false;

    for (final review in reviews) {
      final raw = review.assignedDate == null
          ? start
          : normalizeDate(review.assignedDate!);
      var candidate = clampToBeforeExam(
        raw.isBefore(start) ? start : raw,
        exam,
        start,
      );

      while ((reviewLoadByDay[candidate] ?? 0) >= reviewCap &&
          candidate.isBefore(latestReviewDay)) {
        hasReviewOverflow = true;
        candidate = candidate.add(const Duration(days: 1));
      }

      if ((reviewLoadByDay[candidate] ?? 0) >= reviewCap) {
        hasReviewOverflow = true;
      }

      reviewLoadByDay[candidate] = (reviewLoadByDay[candidate] ?? 0) + 1;
      assignments[review.id] = candidate;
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
        hasReviewOverflow: hasReviewOverflow,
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

    // Evenly distribute overflow topics across active days rather than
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
      hasReviewOverflow: hasReviewOverflow,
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

  /// Triage Rule: Partial -> status 1, assignedDate = next active day from tomorrow.
  TriageUpdate markTopicPartial({
    required Topic topic,
    required DateTime today,
    required ScheduleSettings settings,
  }) {
    final tomorrow = normalizeDate(today).add(const Duration(days: 1));
    final targetDate = nextActiveStudyDay(
      candidate: tomorrow,
      settings: settings,
    );
    return TriageUpdate(
      status: 1,
      revisionStage: topic.revisionStage,
      assignedDate: targetDate,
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
