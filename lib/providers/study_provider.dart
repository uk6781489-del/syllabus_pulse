import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../models/schedule_settings.dart';
import '../services/date_utils.dart';
import '../services/notification_service.dart';
import '../services/reward_service.dart';
import '../services/scheduler_service.dart';
import '../services/syllabus_io_service.dart';

class _UndoEntry {
  final int topicId;
  final int status;
  final int revisionStage;
  final int? assignedDayEpoch;
  final DateTime? completedAt;
  final int doneDelta;
  final int partialDelta;

  const _UndoEntry({
    required this.topicId,
    required this.status,
    required this.revisionStage,
    required this.assignedDayEpoch,
    required this.completedAt,
    required this.doneDelta,
    required this.partialDelta,
  });
}

class TriageFeedback {
  final bool becomesMastered;
  final int coinsAwarded;
  final DateTime? nextDate;

  const TriageFeedback({
    required this.becomesMastered,
    required this.coinsAwarded,
    required this.nextDate,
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
  static const String _keyReviewPreset = 'review_preset';

  final AppDatabase db;
  final NotificationService notificationService;
  final SchedulerService schedulerService;
  final SyllabusIoService ioService;
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  ScheduleSettings _settings = ScheduleSettings.defaults();
  List<Topic> _allTopics = [];
  List<Topic> _todayQueue = [];
  bool _initialized = false;
  bool _isScheduleOverloaded = false;
  double _requiredDailyNew = 0;
  bool _isBusy = false;
  bool _notificationsEnabled = true;
  DateTime _boundToday = DateUtils.today();
  _UndoEntry? _lastUndo;

  StreamSubscription<List<Topic>>? _allTopicsSub;
  StreamSubscription<List<Topic>>? _todayQueueSub;
  Timer? _notifDebounceTimer;

  StudyProvider({
    required this.db,
    required this.notificationService,
    SchedulerService? schedulerService,
    SyllabusIoService? ioService,
  })  : schedulerService = schedulerService ?? const SchedulerService(),
        ioService = ioService ?? const SyllabusIoService();

  ScheduleSettings get settings => _settings;
  List<Topic> get allTopics => _allTopics;
  List<Topic> get todayQueue => _todayQueue;
  bool get initialized => _initialized;
  bool get isScheduleOverloaded => _isScheduleOverloaded;
  double get requiredDailyNew => _requiredDailyNew;
  bool get isBusy => _isBusy;
  bool get notificationsEnabled => _notificationsEnabled;
  DateTime get todayNormalized => _boundToday;
  bool get canUndo => _lastUndo != null;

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

  double get completionProgress =>
      _allTopics.isEmpty ? 0.0 : masteredCount / _allTopics.length;

  bool get isTodayCatchUpDay =>
      _settings.catchUpWeekday != 0 &&
      todayNormalized.weekday == _settings.catchUpWeekday;

  Future<void> initialize() async {
    await _loadSettings();
    _boundToday = DateUtils.today();

    // Auto-load sample syllabus silently on first launch.
    final count = await db.countAllTopics();
    if (count == 0) {
      await db.insertTopicsBatch(SyllabusIoService.sampleCompanions());
    }

    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    _bindStreams();

    await recalculateAll(startDate: _boundToday);
    await reconcileStreakOnForeground();
    _scheduleNotificationsDebounced(immediate: true);

    _initialized = true;
    notifyListeners();
  }

  void _bindStreams() {
    _allTopicsSub?.cancel();
    _allTopicsSub = db.watchAllTopics().listen((rows) {
      _allTopics = rows;
      notifyListeners();
    });
    _bindTodayStream();
  }

  void _bindTodayStream() {
    _todayQueueSub?.cancel();
    _todayQueueSub = db
        .watchTodayQueue(
          todayNormalized: _boundToday,
          hideLowYield: _settings.panicMode,
        )
        .listen((rows) {
      _todayQueue = rows;
      notifyListeners();
    });
  }

  Future<void> _loadSettings() async {
    final defaults = ScheduleSettings.defaults();
    final examIso = await _prefs.getString(_keyExamDate);
    final parsedExam = examIso != null ? DateTime.tryParse(examIso) : null;
    final presetIdx = await _prefs.getInt(_keyReviewPreset) ?? 0;
    final preset = ReviewPreset.values[
        presetIdx.clamp(0, ReviewPreset.values.length - 1)];

    _settings = ScheduleSettings(
      examDate: parsedExam != null
          ? DateUtils.normalize(parsedExam)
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
      reviewPreset: preset,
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
    await _prefs.setInt(_keyReviewPreset, updated.reviewPreset.index);
    _settings = updated;
  }

  Future<void> updateSettings(
    ScheduleSettings updated, {
    bool persistOnly = false,
    bool recalculate = true,
    bool? affectsNotifications,
  }) async {
    final prev = _settings;
    await _saveSettings(updated);

    if (persistOnly) {
      notifyListeners();
      return;
    }

    final shouldRescheduleNotifs = affectsNotifications ??
        (prev.notificationHour != updated.notificationHour ||
            prev.notificationMinute != updated.notificationMinute ||
            prev.catchUpWeekday != updated.catchUpWeekday ||
            prev.examDate != updated.examDate ||
            prev.panicMode != updated.panicMode);

    if (recalculate) {
      await recalculateAll(startDate: todayNormalized);
    }
    if (shouldRescheduleNotifs) {
      _scheduleNotificationsDebounced();
    }
    notifyListeners();
  }

  /// Panic Mode is a query-level filter: no recalculation needed.
  Future<void> togglePanicMode(bool enabled) async {
    final updated = _settings.copyWith(panicMode: enabled);
    await _saveSettings(updated);
    _bindTodayStream();
    _scheduleNotificationsDebounced();
    notifyListeners();
  }

  Future<void> recalculateAll({DateTime? startDate}) async {
    final start = startDate ?? todayNormalized;
    final all = await db.getAllTopics();
    final result = schedulerService.recalculateSchedule(
      allTopics: all,
      settings: _settings,
      startDate: start,
    );
    _isScheduleOverloaded = result.isScheduleOverloaded;
    _requiredDailyNew = result.requiredDailyNew;

    final epochAssignments = <int, int?>{
      for (final entry in result.assignments.entries)
        entry.key:
            entry.value == null ? null : DateUtils.toEpochDay(entry.value!),
    };
    await db.updateAssignedDayEpochsBatch(epochAssignments);
    notifyListeners();
  }

  Future<void> reconcileStreakOnForeground() async {
    final currentToday = DateUtils.today();
    final dateChanged = currentToday != _boundToday;
    _boundToday = currentToday;

    if (dateChanged) {
      _bindTodayStream();
      await recalculateAll(startDate: _boundToday);
    }

    final activity = await db.getActivityForDate(_boundToday);
    final hadActivityToday =
        activity != null && (activity.doneCount + activity.partialCount) > 0;
    final pre = await db.getStreakState();
    final update = RewardService.reconcile(
      currentStreak: pre.currentStreak,
      bestStreak: pre.bestStreak,
      freezesAvailable: pre.freezesAvailable,
      lastActivityDate: pre.lastActivityDate,
      lastFreezeUsedDate: pre.lastFreezeUsedDate,
      hadActivityToday: hadActivityToday,
      today: _boundToday,
      catchUpWeekday: _settings.catchUpWeekday,
    );

    await db.writeStreakState(
      StreakStateCompanion(
        currentStreak: Value(update.currentStreak),
        bestStreak: Value(update.bestStreak),
        freezesAvailable: Value(update.freezesAvailable),
        lastActivityDate: Value(update.lastActivityDate),
        lastFreezeUsedDate: Value(update.lastFreezeUsedDate),
      ),
    );

    _notificationsEnabled = await notificationService.areNotificationsEnabled();
    if (dateChanged) {
      _scheduleNotificationsDebounced(immediate: true);
    }
    notifyListeners();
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
        database: db,
        settings: _settings,
        hideLowYield: _settings.panicMode,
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

  // --- Rewards Helper ---

  Future<int> _recordTriageRewards({
    required Topic topic,
    required int baseCoins,
    required int doneDelta,
    required int partialDelta,
    required String reason,
  }) async {
    final today = DateUtils.today();
    final pre = await db.getStreakState();
    final coins = RewardService.finalizeCoins(
      base: baseCoins,
      currentStreak: pre.currentStreak,
    );
    if (coins > 0) {
      await db.addCoinEntry(topicId: topic.id, amount: coins, reason: reason);
    }
    await db.recordActivity(
      normalized: today,
      doneDelta: doneDelta,
      partialDelta: partialDelta,
      coinsDelta: coins,
    );
    final update = RewardService.reconcile(
      currentStreak: pre.currentStreak,
      bestStreak: pre.bestStreak,
      freezesAvailable: pre.freezesAvailable,
      lastActivityDate: pre.lastActivityDate,
      lastFreezeUsedDate: pre.lastFreezeUsedDate,
      hadActivityToday: (doneDelta + partialDelta) > 0,
      today: today,
      catchUpWeekday: _settings.catchUpWeekday,
    );
    await db.writeStreakState(
      StreakStateCompanion(
        currentStreak: Value(update.currentStreak),
        bestStreak: Value(update.bestStreak),
        freezesAvailable: Value(update.freezesAvailable),
        lastActivityDate: Value(update.lastActivityDate),
        lastFreezeUsedDate: Value(update.lastFreezeUsedDate),
        lifetimeCoins: Value(pre.lifetimeCoins + coins),
      ),
    );
    notifyListeners();
    return coins;
  }

  // --- Triage Actions ---

  Future<TriageFeedback> triageDone(Topic topic) async {
    final preStage = topic.revisionStage;
    _lastUndo = _UndoEntry(
      topicId: topic.id,
      status: topic.status,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: topic.assignedDayEpoch,
      completedAt: topic.completedAt,
      doneDelta: 1,
      partialDelta: 0,
    );

    final outcome = schedulerService.doneOutcome(
      topic: topic,
      today: todayNormalized,
      examDate: _settings.examDate,
      intervals: _settings.reviewIntervals,
    );
    final becomesMastered = outcome.status == 2;

    await db.updateTopicTriage(
      id: topic.id,
      status: outcome.status,
      revisionStage: outcome.revisionStage,
      assignedDayEpoch: outcome.assignedDate == null
          ? null
          : DateUtils.toEpochDay(outcome.assignedDate!),
      completedAt: outcome.completedAt,
    );

    final coins = await _recordTriageRewards(
      topic: topic,
      baseCoins: RewardService.baseCoinsForDone(
        preStage: preStage,
        becomesMastered: becomesMastered,
      ),
      doneDelta: 1,
      partialDelta: 0,
      reason: becomesMastered ? 'mastered' : 'done_stage_$preStage',
    );

    _scheduleNotificationsDebounced();
    return TriageFeedback(
      becomesMastered: becomesMastered,
      coinsAwarded: coins,
      nextDate: outcome.assignedDate,
    );
  }

  Future<TriageFeedback> triagePartial(Topic topic) async {
    _lastUndo = _UndoEntry(
      topicId: topic.id,
      status: topic.status,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: topic.assignedDayEpoch,
      completedAt: topic.completedAt,
      doneDelta: 0,
      partialDelta: 1,
    );

    final tomorrow = todayNormalized.add(const Duration(days: 1));
    final outcome = schedulerService.partialOutcome(
      topic: topic,
      today: todayNormalized,
    );

    await db.updateTopicTriage(
      id: topic.id,
      status: outcome.status,
      revisionStage: outcome.revisionStage,
      assignedDayEpoch: DateUtils.toEpochDay(tomorrow),
      completedAt: null,
    );

    await recalculateAll(startDate: tomorrow);

    final coins = await _recordTriageRewards(
      topic: topic,
      baseCoins: RewardService.coinsPartial,
      doneDelta: 0,
      partialDelta: 1,
      reason: 'partial',
    );

    _scheduleNotificationsDebounced();
    return TriageFeedback(
      becomesMastered: false,
      coinsAwarded: coins,
      nextDate: tomorrow,
    );
  }

  Future<void> triageCarryOver(Topic topic) async {
    _lastUndo = _UndoEntry(
      topicId: topic.id,
      status: topic.status,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: topic.assignedDayEpoch,
      completedAt: topic.completedAt,
      doneDelta: 0,
      partialDelta: 0,
    );

    final tomorrow = todayNormalized.add(const Duration(days: 1));
    await db.updateTopicTriage(
      id: topic.id,
      status: 0,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: null,
      completedAt: null,
    );

    await recalculateAll(startDate: tomorrow);
    _scheduleNotificationsDebounced();
  }

  Future<TriageFeedback> markMastered(Topic topic) async {
    final preStage = topic.revisionStage;
    _lastUndo = _UndoEntry(
      topicId: topic.id,
      status: topic.status,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: topic.assignedDayEpoch,
      completedAt: topic.completedAt,
      doneDelta: 1,
      partialDelta: 0,
    );

    await db.updateTopicTriage(
      id: topic.id,
      status: 2,
      revisionStage: topic.revisionStage,
      assignedDayEpoch: null,
      completedAt: DateTime.now(),
    );

    final coins = await _recordTriageRewards(
      topic: topic,
      baseCoins: RewardService.baseCoinsForDone(
        preStage: preStage,
        becomesMastered: true,
      ),
      doneDelta: 1,
      partialDelta: 0,
      reason: 'manual_mastered',
    );

    _scheduleNotificationsDebounced();
    return TriageFeedback(
      becomesMastered: true,
      coinsAwarded: coins,
      nextDate: null,
    );
  }

  /// Restores the last triaged topic directly WITHOUT recalculating.
  Future<void> undoLast() async {
    final entry = _lastUndo;
    if (entry == null) return;

    await db.updateTopicTriage(
      id: entry.topicId,
      status: entry.status,
      revisionStage: entry.revisionStage,
      assignedDayEpoch: entry.assignedDayEpoch,
      completedAt: entry.completedAt,
    );

    final revertedCoins = await db.revertLatestCoinForTopic(entry.topicId);
    if (entry.doneDelta > 0 || entry.partialDelta > 0 || revertedCoins > 0) {
      await db.recordActivity(
        normalized: todayNormalized,
        doneDelta: -entry.doneDelta,
        partialDelta: -entry.partialDelta,
        coinsDelta: -revertedCoins,
      );
    }

    _lastUndo = null;
    _scheduleNotificationsDebounced();
    notifyListeners();
  }

  /// Moves all of today's unfinished topics to tomorrow. No coins, no streak.
  Future<void> skipToday() async {
    final queue = await db.getTodayQueue(todayNormalized: todayNormalized);
    final tomorrowEpoch = DateUtils.toEpochDay(
      todayNormalized.add(const Duration(days: 1)),
    );
    final updates = <int, int?>{
      for (final topic in queue) topic.id: tomorrowEpoch,
    };
    await db.updateAssignedDayEpochsBatch(updates);
    _lastUndo = null;
    _scheduleNotificationsDebounced();
    notifyListeners();
  }

  Future<Topic?> studyNextTopicEarly() async {
    final todayEpoch = DateUtils.toEpochDay(todayNormalized);
    final all = await db.getAllUnfinishedTopics();
    final candidates = all.where((t) {
      if (_settings.panicMode && t.yieldLevel == 3) return false;
      return t.assignedDayEpoch == null || t.assignedDayEpoch! > todayEpoch;
    }).toList();

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final aEpoch = a.assignedDayEpoch ?? (todayEpoch + 36500);
      final bEpoch = b.assignedDayEpoch ?? (todayEpoch + 36500);
      final cmp = aEpoch.compareTo(bEpoch);
      if (cmp != 0) return cmp;
      return a.yieldLevel.compareTo(b.yieldLevel);
    });

    final chosen = candidates.first;
    await db.updateTopicTriage(
      id: chosen.id,
      status: chosen.status,
      revisionStage: chosen.revisionStage,
      assignedDayEpoch: todayEpoch,
      completedAt: chosen.completedAt,
    );
    _scheduleNotificationsDebounced();
    return chosen;
  }

  // --- CRUD, Bulk, Import/Export & Rewards Reset ---

  Future<void> addTopic({
    required String subject,
    required String chapter,
    required String topicTitle,
    required int yieldLevel,
    String? sourceNote,
    String? notes,
  }) async {
    await db.insertTopic(
      TopicsCompanion.insert(
        subject: subject.trim(),
        chapter: chapter.trim(),
        topicTitle: topicTitle.trim(),
        yieldLevel: Value(yieldLevel),
        sourceNote: Value(
          (sourceNote == null || sourceNote.trim().isEmpty)
              ? null
              : sourceNote.trim(),
        ),
        notes: Value(
          (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
        ),
      ),
    );
    await recalculateAll(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<void> editTopic({
    required Topic existing,
    required String subject,
    required String chapter,
    required String topicTitle,
    required int yieldLevel,
    String? sourceNote,
    String? notes,
  }) async {
    await db.updateTopic(
      existing.copyWith(
        subject: subject.trim(),
        chapter: chapter.trim(),
        topicTitle: topicTitle.trim(),
        yieldLevel: yieldLevel,
        sourceNote: Value(
          (sourceNote == null || sourceNote.trim().isEmpty)
              ? null
              : sourceNote.trim(),
        ),
        notes: Value(
          (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
        ),
      ),
    );
    await recalculateAll(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<void> deleteTopic(int id) async {
    await db.deleteTopic(id);
    await recalculateAll(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<void> bulkDelete(Set<int> ids) async {
    await db.deleteTopicsByIds(ids);
    await recalculateAll(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<void> bulkMarkMastered(Set<int> ids) async {
    await db.bulkMarkMastered(ids, DateTime.now());
    await recalculateAll(startDate: todayNormalized);
    _scheduleNotificationsDebounced();
  }

  Future<void> bulkMoveToToday(Set<int> ids) async {
    await db.bulkMoveToDayEpoch(ids, DateUtils.toEpochDay(todayNormalized));
    _scheduleNotificationsDebounced();
  }

  Future<int> _insertDeduped(List<TopicsCompanion> companions) async {
    final existing = await db.getAllUnfinishedTopics();
    final keys = existing
        .map((t) => '${t.subject}|${t.chapter}|${t.topicTitle}')
        .toSet();
    final fresh = companions
        .where((c) => !keys.contains(
            '${c.subject.value}|${c.chapter.value}|${c.topicTitle.value}'))
        .toList();
    if (fresh.isEmpty) return 0;
    await db.insertTopicsBatch(fresh);
    return fresh.length;
  }

  Future<int> importTopics({bool restoreBackup = false}) async {
    _setBusy(true);
    try {
      final parsed = await ioService.pickAndParseJson(
        preserveProgress: restoreBackup,
      );
      if (parsed == null) return 0;

      final int inserted;
      if (restoreBackup) {
        await db.clearAllTopics();
        await db.insertTopicsBatch(parsed);
        inserted = parsed.length;
      } else {
        inserted = await _insertDeduped(parsed);
      }

      await recalculateAll(startDate: todayNormalized);
      _scheduleNotificationsDebounced(immediate: true);
      return inserted;
    } finally {
      _setBusy(false);
    }
  }

  Future<int> loadSampleSyllabus() async {
    _setBusy(true);
    try {
      final inserted =
          await _insertDeduped(SyllabusIoService.sampleCompanions());
      await recalculateAll(startDate: todayNormalized);
      _scheduleNotificationsDebounced(immediate: true);
      return inserted;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> exportSyllabus() async {
    _setBusy(true);
    try {
      final all = await db.getAllTopics();
      await ioService.saveJsonToFile(all);
    } finally {
      _setBusy(false);
    }
  }

  Future<void> resetRewards() async {
    await db.resetRewardsData();
    notifyListeners();
  }

  Future<void> clearAllData() async {
    _setBusy(true);
    try {
      await db.clearAllTopics();
      _lastUndo = null;
      _isScheduleOverloaded = false;
      _requiredDailyNew = 0;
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
    db.close();
    super.dispose();
  }
}
