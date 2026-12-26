import 'package:flutter_test/flutter_test.dart';
import 'package:syllabus_pulse/data/database.dart';
import 'package:syllabus_pulse/models/schedule_settings.dart';
import 'package:syllabus_pulse/services/date_utils.dart';
import 'package:syllabus_pulse/services/scheduler_service.dart';

Topic _makeTopic({
  required int id,
  int yieldLevel = 2,
  int status = 0,
  int revisionStage = 0,
  int? assignedDayEpoch,
}) {
  return Topic(
    id: id,
    subject: 'Pathology',
    chapter: 'Cardio',
    topicTitle: 'Topic $id',
    yieldLevel: yieldLevel,
    sourceNote: null,
    notes: null,
    status: status,
    revisionStage: revisionStage,
    assignedDayEpoch: assignedDayEpoch,
    completedAt: null,
  );
}

void main() {
  const scheduler = SchedulerService();
  final today = DateTime(2026, 6, 10);

  test('overdue review rolls forward to today', () {
    final oldEpoch = DateUtils.toEpochDay(today.subtract(const Duration(days: 5)));
    final topic = _makeTopic(id: 1, revisionStage: 1, assignedDayEpoch: oldEpoch);
    final settings = ScheduleSettings(
      examDate: today.add(const Duration(days: 30)),
    );

    final res = scheduler.recalculateSchedule(
      allTopics: [topic],
      settings: settings,
      startDate: today,
    );

    expect(res.assignments[1], today);
  });

  test('panicMode excludes Low-Yield fresh topics from rescheduling', () {
    final low = _makeTopic(id: 1, yieldLevel: 3, revisionStage: 0);
    final high = _makeTopic(id: 2, yieldLevel: 1, revisionStage: 0);
    final settings = ScheduleSettings(
      examDate: today.add(const Duration(days: 20)),
      panicMode: true,
    );

    final res = scheduler.recalculateSchedule(
      allTopics: [low, high],
      settings: settings,
      startDate: today,
    );

    expect(res.assignments.containsKey(1), isFalse);
    expect(res.assignments[2], today);
  });

  test('overflow distributes evenly and sets isScheduleOverloaded true', () {
    final topics = List.generate(10, (i) => _makeTopic(id: i + 1));
    final settings = ScheduleSettings(
      examDate: today.add(const Duration(days: 3)),
      dailyNewTopicCap: 1,
      revisionBufferPercent: 0.25,
      catchUpWeekday: 0,
    );

    final res = scheduler.recalculateSchedule(
      allTopics: topics,
      settings: settings,
      startDate: today,
    );

    expect(res.isScheduleOverloaded, isTrue);
    expect(res.requiredDailyNew, greaterThan(1.0));
    expect(res.assignments.length, 10);
  });

  test('doneOutcome clamps review date to examDate - 1 day', () {
    final topic = _makeTopic(id: 1, revisionStage: 2);
    final exam = today.add(const Duration(days: 5));

    final outcome = scheduler.doneOutcome(
      topic: topic,
      today: today,
      examDate: exam,
      intervals: const [3, 7, 21],
    );

    expect(outcome.assignedDate, today.add(const Duration(days: 4)));
  });

  test('zero active days places all topics on startDate', () {
    final topics = [_makeTopic(id: 1), _makeTopic(id: 2)];
    final sunday = DateTime(2026, 6, 14); // Sunday
    final settings = ScheduleSettings(
      examDate: sunday,
      catchUpWeekday: DateTime.sunday,
      revisionBufferPercent: 0.25,
    );

    final res = scheduler.recalculateSchedule(
      allTopics: topics,
      settings: settings,
      startDate: sunday,
    );

    expect(res.assignments[1], sunday);
    expect(res.assignments[2], sunday);
  });

  test('exam date in the past places all topics on today', () {
    final topics = [_makeTopic(id: 1), _makeTopic(id: 2)];
    final settings = ScheduleSettings(
      examDate: today.subtract(const Duration(days: 3)),
      catchUpWeekday: 0,
    );

    final res = scheduler.recalculateSchedule(
      allTopics: topics,
      settings: settings,
      startDate: today,
    );

    expect(res.assignments[1], today);
    expect(res.assignments[2], today);
  });

  test('revision buffer excludes new topics from the final buffer window', () {
    final topics = List.generate(10, (i) => _makeTopic(id: i + 1));
    final exam = today.add(const Duration(days: 20));
    final settings = ScheduleSettings(
      examDate: exam,
      dailyNewTopicCap: 1,
      revisionBufferPercent: 0.25, // 5 buffer days -> deadline = today + 15
      catchUpWeekday: 0,
    );

    final res = scheduler.recalculateSchedule(
      allTopics: topics,
      settings: settings,
      startDate: today,
    );

    final latestAllowed = today.add(const Duration(days: 15));
    for (final date in res.assignments.values) {
      expect(date!.isAfter(latestAllowed), isFalse);
    }
  });
}
