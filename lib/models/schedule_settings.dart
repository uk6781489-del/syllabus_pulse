import 'package:flutter/material.dart';

/// Immutable user preferences governing scheduling and daily notifications.
class ScheduleSettings {
  static const int defaultExamOffsetDays = 90;
  static const int defaultDailyNewTopicCap = 2;
  static const int defaultDailyReviewCap = 2;
  static const int defaultCatchUpWeekday = DateTime.sunday; // 7
  static const double defaultRevisionBufferPercent = 0.25;
  static const bool defaultPanicMode = false;
  static const int defaultNotificationHour = 7;
  static const int defaultNotificationMinute = 30;

  final DateTime examDate;
  final int dailyNewTopicCap;
  final int dailyReviewCap;

  /// Weekday 1..7 (Monday..Sunday), or 0 for no catch-up day.
  final int catchUpWeekday;

  /// Fraction of days before examDate reserved strictly for revision (0.10–0.40).
  final double revisionBufferPercent;

  /// When true, temporarily hides/skips yieldLevel == 3 (Low-Yield) topics.
  final bool panicMode;

  final int notificationHour;
  final int notificationMinute;

  const ScheduleSettings({
    required this.examDate,
    this.dailyNewTopicCap = defaultDailyNewTopicCap,
    this.dailyReviewCap = defaultDailyReviewCap,
    this.catchUpWeekday = defaultCatchUpWeekday,
    this.revisionBufferPercent = defaultRevisionBufferPercent,
    this.panicMode = defaultPanicMode,
    this.notificationHour = defaultNotificationHour,
    this.notificationMinute = defaultNotificationMinute,
  });

  factory ScheduleSettings.defaults([DateTime? now]) {
    final base = now ?? DateTime.now();
    final today = DateTime(base.year, base.month, base.day);
    return ScheduleSettings(
      examDate: today.add(const Duration(days: defaultExamOffsetDays)),
    );
  }

  TimeOfDay get notificationTime =>
      TimeOfDay(hour: notificationHour, minute: notificationMinute);

  ScheduleSettings copyWith({
    DateTime? examDate,
    int? dailyNewTopicCap,
    int? dailyReviewCap,
    int? catchUpWeekday,
    double? revisionBufferPercent,
    bool? panicMode,
    int? notificationHour,
    int? notificationMinute,
  }) {
    final normalizedExam = examDate == null
        ? this.examDate
        : DateTime(examDate.year, examDate.month, examDate.day);

    return ScheduleSettings(
      examDate: normalizedExam,
      dailyNewTopicCap: dailyNewTopicCap ?? this.dailyNewTopicCap,
      dailyReviewCap: dailyReviewCap ?? this.dailyReviewCap,
      catchUpWeekday: catchUpWeekday ?? this.catchUpWeekday,
      revisionBufferPercent:
          revisionBufferPercent ?? this.revisionBufferPercent,
      panicMode: panicMode ?? this.panicMode,
      notificationHour: notificationHour ?? this.notificationHour,
      notificationMinute: notificationMinute ?? this.notificationMinute,
    );
  }

  static String weekdayLabel(int weekday) {
    return switch (weekday) {
      0 => 'None',
      DateTime.monday => 'Monday',
      DateTime.tuesday => 'Tuesday',
      DateTime.wednesday => 'Wednesday',
      DateTime.thursday => 'Thursday',
      DateTime.friday => 'Friday',
      DateTime.saturday => 'Saturday',
      DateTime.sunday => 'Sunday',
      _ => 'Sunday',
    };
  }
}
