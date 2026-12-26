import 'package:flutter/material.dart';

enum ReviewPreset { default_, intensive, relaxed }

class ScheduleSettings {
  static const int defaultExamOffsetDays = 90;
  static const int defaultDailyNewTopicCap = 2;
  static const int defaultDailyReviewCap = 2;
  static const int defaultCatchUpWeekday = DateTime.sunday;
  static const double defaultRevisionBufferPercent = 0.25;
  static const bool defaultPanicMode = false;
  static const int defaultNotificationHour = 7;
  static const int defaultNotificationMinute = 30;
  static const ReviewPreset defaultReviewPreset = ReviewPreset.default_;

  final DateTime examDate;
  final int dailyNewTopicCap;
  final int dailyReviewCap;
  final int catchUpWeekday;
  final double revisionBufferPercent;
  final bool panicMode;
  final int notificationHour;
  final int notificationMinute;
  final ReviewPreset reviewPreset;

  const ScheduleSettings({
    required this.examDate,
    this.dailyNewTopicCap = defaultDailyNewTopicCap,
    this.dailyReviewCap = defaultDailyReviewCap,
    this.catchUpWeekday = defaultCatchUpWeekday,
    this.revisionBufferPercent = defaultRevisionBufferPercent,
    this.panicMode = defaultPanicMode,
    this.notificationHour = defaultNotificationHour,
    this.notificationMinute = defaultNotificationMinute,
    this.reviewPreset = defaultReviewPreset,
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

  List<int> get reviewIntervals => switch (reviewPreset) {
        ReviewPreset.default_ => const [3, 7, 21],
        ReviewPreset.intensive => const [2, 5, 14],
        ReviewPreset.relaxed => const [5, 10, 30],
      };

  ScheduleSettings copyWith({
    DateTime? examDate,
    int? dailyNewTopicCap,
    int? dailyReviewCap,
    int? catchUpWeekday,
    double? revisionBufferPercent,
    bool? panicMode,
    int? notificationHour,
    int? notificationMinute,
    ReviewPreset? reviewPreset,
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
      reviewPreset: reviewPreset ?? this.reviewPreset,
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
