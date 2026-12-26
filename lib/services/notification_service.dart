import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../data/database.dart';
import '../models/schedule_settings.dart';

class NotificationService {
  static const String channelId = 'syllabus_daily_focus';
  static const String channelName = 'Daily Study Focus';
  static const String channelDescription =
      'Morning lock-screen notifications naming your scheduled micro-topics.';

  static const int baseNotificationId = 100;
  static const int testNotificationId = 999;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    try {
      final timeZoneName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timeZoneName));
    } catch (e) {
      debugPrint('Timezone lookup failed, falling back to UTC: $e');
      tz.setLocalLocation(tz.UTC);
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(initSettings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      // Create high-importance channel so alerts appear on the lock screen.
      const channel = AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      );
      await androidPlugin.createNotificationChannel(channel);
    }

    _initialized = true;
  }

  /// Gracefully request Android 13+ POST_NOTIFICATIONS permission.
  Future<bool> requestPermissionIfNeeded() async {
    await initialize();
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return false;

    final granted = await androidPlugin.requestNotificationsPermission();
    return granted ?? false;
  }

  /// Returns true if notifications are currently permitted on the device.
  Future<bool> areNotificationsEnabled() async {
    await initialize();
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return false;

    final enabled = await androidPlugin.areNotificationsEnabled();
    return enabled ?? false;
  }

  /// Cancels all scheduled alerts and schedules a rolling 7-day window.
  Future<void> rescheduleNext7Days({
    required AppDatabase database,
    required ScheduleSettings settings,
  }) async {
    await initialize();
    await _plugin.cancelAll();

    final nowLocal = tz.TZDateTime.now(tz.local);
    final todayNormalized = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);

    final notificationTimeToday = tz.TZDateTime(
      tz.local,
      todayNormalized.year,
      todayNormalized.month,
      todayNormalized.day,
      settings.notificationHour,
      settings.notificationMinute,
    );

    final startIndex = nowLocal.isAfter(notificationTimeToday) ? 1 : 0;

    for (var i = startIndex; i < 7; i++) {
      final targetDate = todayNormalized.add(Duration(days: i));
      final topicsForDay = await database.getTopicsForDate(targetDate);

      final scheduledTime = tz.TZDateTime(
        tz.local,
        targetDate.year,
        targetDate.month,
        targetDate.day,
        settings.notificationHour,
        settings.notificationMinute,
      );

      final isCatchUpDay = settings.catchUpWeekday != 0 &&
          targetDate.weekday == settings.catchUpWeekday;

      String? body;
      String title = "Today's Study Focus";

      if (topicsForDay.isNotEmpty) {
        body = _formatDailyBody(topicsForDay);
      } else if (isCatchUpDay) {
        title = 'Weekly Catch-Up Day';
        body = 'Catch-Up Day: Review tricky notes or rest up.';
      }

      if (body == null) continue;

      await _plugin.zonedSchedule(
        baseNotificationId + i,
        title,
        body,
        scheduledTime,
        _buildDetails(title: title, body: body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  /// Immediately displays a test notification to confirm channel & permissions.
  Future<void> sendTestNotification() async {
    await initialize();
    await requestPermissionIfNeeded();

    const title = 'SyllabusPulse Test Alert';
    const body =
        'Study: Heart Failure Pathophysiology • Review: Renal Tubular Acidosis';

    await _plugin.show(
      testNotificationId,
      title,
      body,
      _buildDetails(title: title, body: body),
    );
  }

  NotificationDetails _buildDetails({
    required String title,
    required String body,
  }) {
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
      ),
      category: AndroidNotificationCategory.reminder,
    );
    return NotificationDetails(android: androidDetails);
  }

  String _formatDailyBody(List<Topic> topics) {
    final studyTitles = topics
        .where((t) => t.revisionStage == 0)
        .map((t) => t.topicTitle)
        .toList();
    final reviewTitles = topics
        .where((t) => t.revisionStage > 0)
        .map((t) => t.topicTitle)
        .toList();

    final segments = <String>[];
    if (studyTitles.isNotEmpty) {
      segments.add('Study: ${_summarizeTitles(studyTitles)}');
    }
    if (reviewTitles.isNotEmpty) {
      segments.add('Review: ${_summarizeTitles(reviewTitles)}');
    }
    return segments.join(' • ');
  }

  String _summarizeTitles(List<String> titles) {
    if (titles.length <= 2) {
      return titles.join(', ');
    }
    return '${titles[0]}, ${titles[1]} +${titles.length - 2} more';
  }
}
