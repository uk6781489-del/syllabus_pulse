import 'dart:async';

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
  static const int windowDays = 14;
  static const int testNotificationId = 999;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  Future<void> _activeScheduleChain = Future<void>.value();
  VoidCallback? onNotificationTap;

  Future<void> init() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    try {
      final tzInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(tzInfo.identifier));
    } catch (e) {
      debugPrint('TZ init failed: $e');
      tz.setLocalLocation(tz.UTC);
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        onNotificationTap?.call();
      },
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp ?? false) {
      onNotificationTap?.call();
    }

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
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

  Future<bool> requestPermissionIfNeeded() async {
    await init();
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return false;

    final granted = await androidPlugin.requestNotificationsPermission();
    return granted ?? false;
  }

  Future<bool> areNotificationsEnabled() async {
    await init();
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return false;

    final enabled = await androidPlugin.areNotificationsEnabled();
    return enabled ?? false;
  }

  /// Schedules a serialized rolling 14-day window (IDs 100..113).
  Future<void> rescheduleNext7Days({
    required AppDatabase database,
    required ScheduleSettings settings,
    required bool hideLowYield,
  }) {
    final nextRun = _activeScheduleChain.then(
      (_) => _performReschedule(
        database: database,
        settings: settings,
        hideLowYield: hideLowYield,
      ),
    );
    _activeScheduleChain = nextRun.catchError((Object e) {
      debugPrint('Notification reschedule error: $e');
    });
    return nextRun;
  }

  Future<void> _performReschedule({
    required AppDatabase database,
    required ScheduleSettings settings,
    required bool hideLowYield,
  }) async {
    await init();
    await _plugin.cancelAll();

    final unfinished = await database.getAllUnfinishedTopics();
    if (unfinished.isEmpty) return;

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

    for (var i = startIndex; i < windowDays; i++) {
      final targetDate = todayNormalized.add(Duration(days: i));
      final topicsForDay = await database.getTopicsForDate(
        targetDate,
        hideLowYield: hideLowYield,
      );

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

      String? title;
      String? body;

      if (topicsForDay.isNotEmpty) {
        title = topicsForDay.length == 1
            ? '1 topic today'
            : '${topicsForDay.length} topics today';
        body = _formatDailyBody(topicsForDay);
      } else if (isCatchUpDay) {
        title = 'Catch-Up Day';
        body = 'Review tricky notes or rest up.';
      }

      if (title == null || body == null) continue;

      await _plugin.zonedSchedule(
        baseNotificationId + i,
        title,
        body,
        scheduledTime,
        _buildDetails(title: title, body: body),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'today',
      );
    }
  }

  Future<void> sendTestNotification() async {
    await init();
    await requestPermissionIfNeeded();

    const title = '2 topics today';
    const body =
        'Study: Heart Failure Pathophysiology • Review: Renal Tubular Acidosis';

    await _plugin.show(
      testNotificationId,
      title,
      body,
      _buildDetails(title: title, body: body),
      payload: 'today',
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
