import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../models/schedule_settings.dart';
import '../services/notification_service.dart';
import '../services/scheduler_service.dart';
import '../services/syllabus_io_service.dart';

class StudyProvider extends ChangeNotifier {
  static const String _keyExamDate = 'exam_date_iso';
  static const String _keyDailyNewCap = 'daily_new_topic_cap';
  static const String _keyDailyReviewCap = 'daily_review_cap';
  static const String _keyCatchUpWeekday = 'catch_up_weekday';
  static const String _keyRevisionBuffer = 'revision_buffer_percent';
  static const String _keyPanicMode = 'panic_mode';
  static const String _keyNotifHour = 'notification_hour';
  static const String _keyNotifMinute = 'notification_minute';

  final AppDatabase database;
  final NotificationService notificationService;
  final SchedulerService schedulerService;
  final SyllabusIoService ioService;
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  ScheduleSettings _settings = ScheduleSettings.defaults();
  List<Topic> _allTopics = [];
  List<Topic> _todayQueue = [];
  bool _isScheduleOverloaded = false;
  bool _isBusy = false;
  bool _notificationsEnabled = true;

  StreamSubscription<List<Topic>>? _allTopicsSub;
  StreamSubscription<List<Topic>>? _todayQueueSub;

  StudyProvider({
    required this.database,
    required this.notificationService,
    SchedulerService? schedulerService,
    SyllabusIoService? ioService,
  })  : schedulerService = schedulerService ?? const SchedulerService(),
        ioService = ioService ?? const SyllabusIoService();

  ScheduleSettings get settings => _settings;
  List<Topic> get allTopics => _allTopics;
  List<Topic> get todayQueue => _todayQueue;
  bool get isScheduleOverloaded => _isScheduleOverloaded;
  bool get isBusy => _isBusy;
  bool get notificationsEnabled => _notificationsEnabled;

  DateTime get todayNormalized => SchedulerService.normalizeDate(DateTime.now());

  int get daysUntilExam {
    final diff = _settings.examDate.difference(todayNormalized).inDays;
    return diff < 0 ? 0 : diff;
  }

  int get totalTopicCount => _allTopics.length;
  int get masteredCount => _allTopics.where((t) => t.status == 2).length;
  int get inReviewCount =>
      _allTopics.where((t) => t.status != 2 && t.revisionStage > 0).length;
  int get pendingCount =>
      _allTopics.where((t) => t.status != 2 && t.revisionStage == 0).length;

  double get completionProgress {
    if (_allTopics.isEmpty) return 0.0;
    return masteredCount / _allTopics.length;
  }

  bool get isTodayCatchUpDay =>
      _settings.catchUpWeekday != 0 &&
      todayNormalized.weekday == _settings.catchUpWeekday;

  Future<void> initialize() async {
    await _loadSettings();
    _notificationsEnabled = await notificationService.areNotificationsEnabled();

    _bindStreams();

    // Ensure schedule dates and rolling notifications are fresh on launch.
    await _recalculateAndPersist(startDate: todayNormalized);
    await notificationService.requestPermissionIfNeeded();
    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    await _rescheduleNotificationsSafe();
    notifyListeners();
  }

  void _bindStreams() {
    _allTopicsSub?.cancel();
    _todayQueueSub?.cancel();

    _allTopicsSub = database.watchAllTopics().listen((rows) {
      _allTopics = rows;
      notifyListeners();
    });

    _todayQueueSub = database.watchTodayQueue(todayNormalized).listen((rows) {
      _todayQueue = rows;
      notifyListeners();
    });
  }

  Future<void> _loadSettings() async {
    final defaults = ScheduleSettings.defaults();
    final examIso = await _prefs.getString(_keyExamDate);
    final parsedExam =
        examIso != null ? DateTime.tryParse(examIso) : null;

    _settings = ScheduleSettings(
      examDate: parsedExam != null
          ? SchedulerService.normalizeDate(parsedExam)
          : defaults.examDate,
      dailyNewTopicCap:
          await _prefs.getInt(_keyDailyNewCap) ?? defaults.dailyNewTopicCap,
      dailyReviewCap:
          await _prefs.getInt(_keyDailyReviewCap) ?? defaults.dailyReviewCap,
      catchUpWeekday:
          await _prefs.getInt(_keyCatchUpWeekday) ?? defaults.catchUpWeekday,
      revisionBufferPercent: await _prefs.getDouble(_keyRevisionBuffer) ??
          defaults.revisionBufferPercent,
      panicMode: await _prefs.getBool(_keyPanicMode) ?? defaults.panicMode,
      notificationHour:
          await _prefs.getInt(_keyNotifHour) ?? defaults.notificationHour,
      notificationMinute:
          await _prefs.getInt(_keyNotifMinute) ?? defaults.notificationMinute,
    );
  }

  Future<void> _saveSettings(ScheduleSettings updated) async {
    await _prefs.setString(_keyExamDate, updated.examDate.toIso8601String());
    await _prefs.setInt(_keyDailyNewCap, updated.dailyNewTopicCap);
    await _prefs.setInt(_keyDailyReviewCap, updated.dailyReviewCap);
    await _prefs.setInt(_keyCatchUpWeekday, updated.catchUpWeekday);
    await _prefs.setDouble(_keyRevisionBuffer, updated.revisionBufferPercent);
    await _prefs.setBool(_keyPanicMode, updated.panicMode);
    await _prefs.setInt(_keyNotifHour, updated.notificationHour);
    await _prefs.setInt(_keyNotifMinute, updated.notificationMinute);
    _settings = updated;
  }

  Future<void> updateSettings(
    ScheduleSettings updated, {
    bool recalculate = true,
  }) async {
    _setBusy(true);
    try {
      await _saveSettings(updated);
      if (recalculate) {
        await _recalculateAndPersist(startDate: todayNormalized);
      }
      await _rescheduleNotificationsSafe();
    } finally {
      _setBusy(false);
    }
  }

  Future<void> togglePanicMode(bool enabled) async {
    await updateSettings(_settings.copyWith(panicMode: enabled));
  }

  Future<void> _recalculateAndPersist({required DateTime startDate}) async {
    final all = await database.getAllTopics();
    final result = schedulerService.recalculateSchedule(
      allTopics: all,
      settings: _settings,
      startDate: startDate,
    );
    _isScheduleOverloaded = result.isScheduleOverloaded;
    await database.updateAssignedDatesBatch(result.assignments);
  }

  Future<void> _rescheduleNotificationsSafe() async {
    try {
      await notificationService.rescheduleNext7Days(
        database: database,
        settings: _settings,
      );
      _notificationsEnabled =
          await notificationService.areNotificationsEnabled();
    } catch (e) {
      debugPrint('Failed to reschedule notifications: $e');
    }
  }

  Future<void> refreshNotificationStatus() async {
    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    notifyListeners();
  }

  Future<void> sendTestNotification() async {
    await notificationService.sendTestNotification();
    await refreshNotificationStatus();
  }

  // --- End-of-Day Triage Actions (each returns previous snapshot for Undo) ---

  Future<Topic> markTopicDone(Topic topic) async {
    final snapshot = topic;
    final update = schedulerService.markTopicDone(
      topic: topic,
      today: todayNormalized,
      examDate: _settings.examDate,
    );

    await database.updateTopicTriage(
      id: topic.id,
      status: update.status,
      revisionStage: update.revisionStage,
      assignedDate: update.assignedDate,
      completedAt: update.completedAt,
    );
    await _rescheduleNotificationsSafe();
    return snapshot;
  }

  Future<Topic> markTopicPartial(Topic topic) async {
    final snapshot = topic;
    final tomorrow = todayNormalized.add(const Duration(days: 1));
    final update = schedulerService.markTopicPartial(
      topic: topic,
      today: todayNormalized,
    );

    await database.updateTopicTriage(
      id: topic.id,
      status: update.status,
      revisionStage: update.revisionStage,
      assignedDate: update.assignedDate,
      completedAt: update.completedAt,
    );

    if (update.shouldRecalculateFromTomorrow) {
      await _recalculateAndPersist(startDate: tomorrow);
    }
    await _rescheduleNotificationsSafe();
    return snapshot;
  }

  Future<Topic> carryOverTopic(Topic topic) async {
    final snapshot = topic;
    final tomorrow = todayNormalized.add(const Duration(days: 1));
    final update = schedulerService.carryOverTopic(topic: topic);

    await database.updateTopicTriage(
      id: topic.id,
      status: update.status,
      revisionStage: update.revisionStage,
      assignedDate: update.assignedDate,
      completedAt: update.completedAt,
    );

    if (update.shouldRecalculateFromTomorrow) {
      await _recalculateAndPersist(startDate: tomorrow);
    }
    await _rescheduleNotificationsSafe();
    return snapshot;
  }

  Future<void> restoreTopicSnapshot(Topic snapshot) async {
    await database.updateTopic(snapshot);
    await _recalculateAndPersist(startDate: todayNormalized);
    await _rescheduleNotificationsSafe();
  }

  /// Pulls the next upcoming unfinished topic to today when queue is empty.
  Future<Topic?> studyNextTopicEarly() async {
    final today = todayNormalized;
    final all = await database.getUnfinishedTopics();
    final candidates = all.where((t) {
      if (_settings.panicMode && t.yieldLevel == 3 && t.revisionStage == 0) {
        return false;
      }
      final date = t.assignedDate;
      return date == null || date.isAfter(today);
    }).toList();

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final aDate = a.assignedDate ?? today.add(const Duration(days: 3650));
      final bDate = b.assignedDate ?? today.add(const Duration(days: 3650));
      final dateCmp = aDate.compareTo(bDate);
      if (dateCmp != 0) return dateCmp;

      final yieldCmp = a.yieldLevel.compareTo(b.yieldLevel);
      if (yieldCmp != 0) return yieldCmp;

      return a.id.compareTo(b.id);
    });

    final chosen = candidates.first;
    await database.updateTopicTriage(
      id: chosen.id,
      status: chosen.status,
      revisionStage: chosen.revisionStage,
      assignedDate: today,
      completedAt: chosen.completedAt,
    );
    await _rescheduleNotificationsSafe();
    return chosen;
  }

  // --- CRUD & Import/Export ---

  Future<void> addTopic({
    required String subject,
    required String chapter,
    required String topicTitle,
    required int yieldLevel,
    String? sourceNote,
  }) async {
    final cleanedNote =
        (sourceNote == null || sourceNote.trim().isEmpty)
            ? null
            : sourceNote.trim();

    await database.insertTopic(
      TopicsCompanion.insert(
        subject: subject.trim(),
        chapter: chapter.trim(),
        topicTitle: topicTitle.trim(),
        yieldLevel: Value(yieldLevel),
        sourceNote: Value(cleanedNote),
      ),
    );
    await _recalculateAndPersist(startDate: todayNormalized);
    await _rescheduleNotificationsSafe();
  }

  Future<void> editTopic({
    required Topic existing,
    required String subject,
    required String chapter,
    required String topicTitle,
    required int yieldLevel,
    String? sourceNote,
  }) async {
    final cleanedNote =
        (sourceNote == null || sourceNote.trim().isEmpty)
            ? null
            : sourceNote.trim();

    await database.updateTopic(
      existing.copyWith(
        subject: subject.trim(),
        chapter: chapter.trim(),
        topicTitle: topicTitle.trim(),
        yieldLevel: yieldLevel,
        sourceNote: Value(cleanedNote),
      ),
    );
    await _recalculateAndPersist(startDate: todayNormalized);
    await _rescheduleNotificationsSafe();
  }

  Future<void> deleteTopic(int id) async {
    await database.deleteTopic(id);
    await _recalculateAndPersist(startDate: todayNormalized);
    await _rescheduleNotificationsSafe();
  }

  Future<int> importSyllabusFromJson() async {
    _setBusy(true);
    try {
      final parsed = await ioService.pickAndParseJson();
      if (parsed == null) return 0;
      await database.insertTopicsBatch(parsed);
      await _recalculateAndPersist(startDate: todayNormalized);
      await _rescheduleNotificationsSafe();
      return parsed.length;
    } finally {
      _setBusy(false);
    }
  }

  Future<int> loadSampleSyllabus() async {
    _setBusy(true);
    try {
      final samples = ioService.buildSampleSyllabus();
      await database.insertTopicsBatch(samples);
      await _recalculateAndPersist(startDate: todayNormalized);
      await _rescheduleNotificationsSafe();
      return samples.length;
    } finally {
      _setBusy(false);
    }
  }

  Future<String?> exportSyllabus() async {
    _setBusy(true);
    try {
      final all = await database.getAllTopics();
      return await ioService.exportTopicsToJsonFile(all);
    } finally {
      _setBusy(false);
    }
  }

  Future<void> clearAllData() async {
    _setBusy(true);
    try {
      await database.clearAllTopics();
      _isScheduleOverloaded = false;
      await _rescheduleNotificationsSafe();
    } finally {
      _setBusy(false);
    }
  }

  void _setBusy(bool value) {
    _isBusy = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _allTopicsSub?.cancel();
    _todayQueueSub?.cancel();
    database.close();
    super.dispose();
  }
}
