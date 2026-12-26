import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Core table for source-agnostic micro-topics.
class Topics extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get subject => text()();
  TextColumn get chapter => text()();
  TextColumn get topicTitle => text()();

  /// 1 = High-Yield, 2 = Medium-Yield, 3 = Low-Yield
  IntColumn get yieldLevel => integer().withDefault(const Constant(2))();

  /// Optional resource pointer: book page, PDF note, or http(s) URL.
  TextColumn get sourceNote => text().nullable()();

  /// 0 = pending, 1 = partial, 2 = mastered/done
  IntColumn get status => integer().withDefault(const Constant(0))();

  /// 0 = fresh study, 1 = 3-day review, 2 = 7-day review, 3 = 21-day review
  IntColumn get revisionStage => integer().withDefault(const Constant(0))();

  /// Always normalized to YYYY-MM-DD 00:00:00 local time.
  DateTimeColumn get assignedDate => dateTime().nullable()();

  /// Timestamp set when topic reaches Mastery (status = 2).
  DateTimeColumn get completedAt => dateTime().nullable()();
}

@DriftDatabase(tables: [Topics])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          // Future schema migrations go here cleanly.
        },
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'syllabus_pulse_db');
  }

  static DateTime normalizeDate(DateTime dt) =>
      DateTime(dt.year, dt.month, dt.day);

  /// 1. Watch today's queue: assignedDate <= todayNormalized and status != 2,
  /// ordered by revisionStage desc, then yieldLevel asc, then id asc.
  Stream<List<Topic>> watchTodayQueue(DateTime today) {
    final normalizedToday = normalizeDate(today);
    return (select(topics)
          ..where(
            (t) =>
                t.status.isNotValue(2) &
                t.assignedDate.isNotNull() &
                t.assignedDate.isSmallerOrEqualValue(normalizedToday),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.revisionStage),
            (t) => OrderingTerm.asc(t.yieldLevel),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .watch();
  }

  /// Watch all topics ordered by subject, chapter, and id (for Syllabus UI).
  Stream<List<Topic>> watchAllTopics() {
    return (select(topics)
          ..orderBy([
            (t) => OrderingTerm.asc(t.subject),
            (t) => OrderingTerm.asc(t.chapter),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .watch();
  }

  /// 2. Fetch all topics grouped/sorted by subject, chapter, and id.
  Future<List<Topic>> getAllTopics() {
    return (select(topics)
          ..orderBy([
            (t) => OrderingTerm.asc(t.subject),
            (t) => OrderingTerm.asc(t.chapter),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  /// Fetch all unfinished topics (status != 2).
  Future<List<Topic>> getUnfinishedTopics() {
    return (select(topics)
          ..where((t) => t.status.isNotValue(2))
          ..orderBy([
            (t) => OrderingTerm.asc(t.yieldLevel),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  /// 3. Fetch unfinished topics assigned to a specific normalized date.
  Future<List<Topic>> getTopicsForDate(DateTime targetDate) {
    final normalized = normalizeDate(targetDate);
    return (select(topics)
          ..where(
            (t) =>
                t.status.isNotValue(2) &
                t.assignedDate.equals(normalized),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.revisionStage),
            (t) => OrderingTerm.asc(t.yieldLevel),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }

  /// Fetch a single topic by id.
  Future<Topic?> getTopicById(int id) {
    return (select(topics)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 4. Batch-insert imported JSON topics inside a single transaction.
  Future<void> insertTopicsBatch(List<TopicsCompanion> entries) async {
    if (entries.isEmpty) return;
    await transaction(() async {
      await batch((b) {
        b.insertAll(topics, entries);
      });
    });
  }

  /// 5a. Add a single micro-topic.
  Future<int> insertTopic(TopicsCompanion entry) {
    return into(topics).insert(entry);
  }

  /// 5b. Edit/replace an existing topic row.
  Future<bool> updateTopic(Topic topic) {
    return update(topics).replace(topic);
  }

  /// 5c. Update triage state fields for a specific topic.
  Future<void> updateTopicTriage({
    required int id,
    required int status,
    required int revisionStage,
    required DateTime? assignedDate,
    required DateTime? completedAt,
  }) async {
    final normalized =
        assignedDate == null ? null : normalizeDate(assignedDate);
    await (update(topics)..where((t) => t.id.equals(id))).write(
      TopicsCompanion(
        status: Value(status),
        revisionStage: Value(revisionStage),
        assignedDate: Value(normalized),
        completedAt: Value(completedAt),
      ),
    );
  }

  /// 5d. Update schedule assigned dates in a single batch transaction.
  Future<void> updateAssignedDatesBatch(Map<int, DateTime?> assignments) async {
    if (assignments.isEmpty) return;
    await transaction(() async {
      for (final entry in assignments.entries) {
        final normalized =
            entry.value == null ? null : normalizeDate(entry.value!);
        await (update(topics)..where((t) => t.id.equals(entry.key))).write(
          TopicsCompanion(assignedDate: Value(normalized)),
        );
      }
    });
  }

  /// 5e. Delete a single topic by id.
  Future<int> deleteTopic(int id) {
    return (delete(topics)..where((t) => t.id.equals(id))).go();
  }

  /// 5f. Clear all topics from the database.
  Future<void> clearAllTopics() async {
    await delete(topics).go();
  }
}
