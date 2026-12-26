import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../models/schedule_settings.dart';
import '../services/notification_service.dart';
import '../services/scheduler_service.dart';
import '../services/syllabus_io_service.dart';

/// Captures exact pre-triage state so Undo restores the full schedule cleanly.
class TriageUndoSnapshot {
  final Topic previousTopic;
  final Map<int, DateTime?> previousAssignments;
  final bool previousOverloaded;

  const TriageUndoSnapshot({
    required this.previousTopic,
    required this.previousAssignments,
    required this.previousOverloaded,
  });
}

class TriageActionResult {
  final TriageUndoSnapshot snapshot;
  final DateTime? scheduledDate;

  const TriageActionResult({
    required this.snapshot,
    required this.scheduledDate,
  });
}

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
  bool _hasReviewOverflow = false;
  bool _isBusy = false;
  bool _notificationsEnabled = true;
  DateTime _boundToday = SchedulerService.normalizeDate(DateTime.now());

  StreamSubscription<List<Topic>>? _allTopicsSub;
  StreamSubscription<List<Topic>>? _todayQueueSub;
  Timer? _notifDebounceTimer;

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
  bool get hasReviewOverflow => _hasReviewOverflow;
  bool get isBusy => _isBusy;
  bool get notificationsEnabled => _notificationsEnabled;

  DateTime get todayNormalized => _boundToday;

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
    _boundToday = SchedulerService.normalizeDate(DateTime.now());
    _notificationsEnabled = await notificationService.areNotificationsEnabled();

    _bindStreams();

    await _recalculateAndPersist(startDate: _boundToday);
    _scheduleNotificationsDebounced(immediate: true);
    notifyListeners();
  }

  /// Called by MainShell when the app returns to the foreground.
  /// Handles midnight rollovers and permission changes made in Android Settings.
  Future<void> handleAppResumed() async {
    final currentToday = SchedulerService.normalizeDate(DateTime.now());
    final dateChanged = currentToday != _boundToday;

    _notificationsEnabled = await notificationService.areNotificationsEnabled();

    if (dateChanged) {
      _boundToday = currentToday;
      _bindTodayStream();
      await _recalculateAndPersist(startDate: _boundToday);
      _scheduleNotificationsDebounced(immediate: true);
    }
    notifyListeners();
  }

  void _bindStreams() {
    _allTopicsSub?.cancel();
    _allTopicsSub = database.watchAllTopics().listen((rows) {
      _allTopics = rows;
      notifyListeners();
    });
    _bindTodayStream();
  }

  void _bindTodayStream() {
    _todayQueueSub?.cancel();
    _todayQueueSub = database.watchTodayQueue(_boundToday).listen((rows) {
      _todayQueue = rows;
      notifyListeners();
    });
  }

  Future<void> _loadSettings() async {
    final defaults = ScheduleSettings.defaults();
    final examIso = await _prefs.getString(_keyExamDate);
    final parsedExam = examIso != null ? DateTime.tryParse(examIso) : null;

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
      _scheduleNotificationsDebounced();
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
    _hasReviewOverflow = result.hasReviewOverflow;
    await database.updateAssignedDatesBatch(result.assignments);
  }

  void _scheduleNotificationsDebounced({bool immediate = false}) {
    _notifDebounceTimer?.cancel();
    if (immediate) {
      unawaited(_runNotificationReschedule());
      return;
    }
    _notifDebounceTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_runNotificationReschedule());
    });
  }

  Future<void> _runNotificationReschedule() async {
    try {
      await notificationService.rescheduleNext7Days(
        database: database,
        settings: _settings,
      );
      _notificationsEnabled =
          await notificationService.areNotificationsEnabled();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to reschedule notifications: $e');
    }
  }

  Future<bool> requestNotificationPermission() async {
    final granted = await notificationService.requestPermissionIfNeeded();
    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    if (granted) {
      _scheduleNotificationsDebounced(immediate: true);
    }
    notifyListeners();
    return granted;
  }

  Future<void> sendTestNotification() async {
    await notificationService.sendTestNotification();
    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    notifyListeners();
  }

  Future<TriageUndoSnapshot> _captureSnapshot(Topic topic) async {
    final all = await database.getAllTopics();
    final assignments = <int, DateTime?>{
      for (final t in all) t.id: t.assignedDate,
    };
    return TriageUndoSnapshot(
      previousTopic: topic,
      previousAssignments: assignments,
      previousOverloaded: _isScheduleOverloaded,
    );
  }

  // --- End-of-Day Triage Actions ---

  Future<TriageActionResult> markTopicDone(Topic topic) async {
    final snapshot = await _captureSnapshot(topic);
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
    _scheduleNotificationsDebounced();
    return TriageActionResult(
      snapshot: snapshot,
      scheduledDate: update.assignedDate,
    );
  }

  Future<TriageActionResult> markTopicPartial(Topic topic) async {
    final snapshot = await _captureSnapshot(topic);
    final tomorrow = todayNormalized.add(const Duration(days: 1));
    final update = schedulerService.markTopicPartial(
      topic: topic,
      today: todayNormalized,
      settings: _settings,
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
    _scheduleNotificationsDebounced();
    return TriageActionResult(
      snapshot: snapshot,
      scheduledDate: update.assignedDate,
    );
  }

  Future<TriageActionResult> carryOverTopic(Topic topic) async {
    final snapshot = await _captureSnapshot(topic);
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
    _scheduleNotificationsDebounced();
    return TriageActionResult(
      snapshot: snapshot,
      scheduledDate: null,
    );
  }

  /// True Undo: restores both the topic row and exact prior date assignments.
  Future<void> restoreUndoSnapshot(TriageUndoSnapshot snapshot) async {
    await database.updateTopic(snapshot.previousTopic);
    await database.updateAssignedDatesBatch(snapshot.previousAssignments);
    _isScheduleOverloaded = snapshot.previousOverloaded;
    _scheduleNotificationsDebounced();
    notifyListeners();
  }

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
    _scheduleNotificationsDebounced();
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
    _scheduleNotificationsDebounced();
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
    _scheduleNotificationsDebounced();
  }

  Future<TriageUndoSnapshot> deleteTopic(Topic topic) async {
    final snapshot = await _captureSnapshot(topic);
    await database.deleteTopic(topic.id);
    await _recalculateAndPersist(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
    return snapshot;
  }

  Future<void> restoreDeletedTopic(TriageUndoSnapshot snapshot) async {
    final t = snapshot.previousTopic;
    await database.insertTopic(
      TopicsCompanion.insert(
        subject: t.subject,
        chapter: t.chapter,
        topicTitle: t.topicTitle,
        yieldLevel: Value(t.yieldLevel),
        sourceNote: Value(t.sourceNote),
        status: Value(t.status),
        revisionStage: Value(t.revisionStage),
        assignedDate: Value(t.assignedDate),
        completedAt: Value(t.completedAt),
      ),
    );
    await _recalculateAndPersist(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<int> importSyllabusFromJson({bool restoreBackup = false}) async {
    _setBusy(true);
    try {
      final parsed = await ioService.pickAndParseJson(
        preserveProgress: restoreBackup,
      );
      if (parsed == null) return 0;

      if (restoreBackup) {
        await database.clearAllTopics();
      }
      await database.insertTopicsBatch(parsed);
      await _recalculateAndPersist(startDate: todayNormalized);
      _scheduleNotificationsDebounced(immediate: true);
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
      _scheduleNotificationsDebounced(immediate: true);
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
      _hasReviewOverflow = false;
      _scheduleNotificationsDebounced(immediate: true);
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
    _notifDebounceTimer?.cancel();
    _allTopicsSub?.cancel();
    _todayQueueSub?.cancel();
    database.close();
    super.dispose();
  }
}
