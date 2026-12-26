import 'package:flutter_test/flutter_test.dart';
import 'package:syllabus_pulse/services/reward_service.dart';

void main() {
  final today = DateTime(2026, 6, 10);

  group('RewardService coin calculations', () {
    test('baseCoinsForDone returns stage coins and mastered bonus', () {
      expect(
        RewardService.baseCoinsForDone(preStage: 0, becomesMastered: false),
        10,
      );
      expect(
        RewardService.baseCoinsForDone(preStage: 1, becomesMastered: false),
        15,
      );
      expect(
        RewardService.baseCoinsForDone(preStage: 2, becomesMastered: false),
        20,
      );
      expect(
        RewardService.baseCoinsForDone(preStage: 3, becomesMastered: false),
        30,
      );
      expect(
        RewardService.baseCoinsForDone(preStage: 3, becomesMastered: true),
        130,
      );
      expect(
        RewardService.baseCoinsForDone(preStage: 0, becomesMastered: true),
        110,
      );
    });

    test('streakMultiplier hits all exact boundaries', () {
      expect(RewardService.streakMultiplier(0), 1.00);
      expect(RewardService.streakMultiplier(2), 1.00);
      expect(RewardService.streakMultiplier(3), 1.10);
      expect(RewardService.streakMultiplier(6), 1.10);
      expect(RewardService.streakMultiplier(7), 1.25);
      expect(RewardService.streakMultiplier(13), 1.25);
      expect(RewardService.streakMultiplier(14), 1.50);
      expect(RewardService.streakMultiplier(29), 1.50);
      expect(RewardService.streakMultiplier(30), 1.75);
      expect(RewardService.streakMultiplier(100), 1.75);
    });

    test('finalizeCoins rounds correctly', () {
      expect(RewardService.finalizeCoins(base: 15, currentStreak: 3), 17);
      expect(RewardService.finalizeCoins(base: 10, currentStreak: 7), 13);
      expect(RewardService.finalizeCoins(base: 20, currentStreak: 30), 35);
    });
  });

  group('RewardService.reconcile', () {
    test('first-ever activity starts streak at 1', () {
      final res = RewardService.reconcile(
        currentStreak: 0,
        bestStreak: 0,
        freezesAvailable: 0,
        lastActivityDate: null,
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 1);
      expect(res.bestStreak, 1);
      expect(res.lastActivityDate, today);
    });

    test('same-day second activity does not double-count', () {
      final res = RewardService.reconcile(
        currentStreak: 4,
        bestStreak: 4,
        freezesAvailable: 0,
        lastActivityDate: today,
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 4);
      expect(res.bestStreak, 4);
    });

    test('consecutive day increments streak and updates best', () {
      final res = RewardService.reconcile(
        currentStreak: 5,
        bestStreak: 5,
        freezesAvailable: 0,
        lastActivityDate: today.subtract(const Duration(days: 1)),
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 6);
      expect(res.bestStreak, 6);
    });

    test('single missed day with 1 freeze preserves streak and increments', () {
      final res = RewardService.reconcile(
        currentStreak: 5,
        bestStreak: 5,
        freezesAvailable: 1,
        lastActivityDate: today.subtract(const Duration(days: 2)),
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 6);
      expect(res.freezesAvailable, 0);
      expect(res.lastFreezeUsedDate, today);
    });

    test('two missed days with 1 freeze resets streak but preserves best', () {
      final res = RewardService.reconcile(
        currentStreak: 9,
        bestStreak: 12,
        freezesAvailable: 1,
        lastActivityDate: today.subtract(const Duration(days: 3)),
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 1);
      expect(res.bestStreak, 12);
    });

    test('catch-up day protects single miss without consuming freeze', () {
      // 2026-06-14 is a Sunday
      final sunday = DateTime(2026, 6, 14);
      final friday = DateTime(2026, 6, 12);
      final res = RewardService.reconcile(
        currentStreak: 4,
        bestStreak: 4,
        freezesAvailable: 1,
        lastActivityDate: friday,
        lastFreezeUsedDate: null,
        hadActivityToday: false,
        today: sunday,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 4);
      expect(res.freezesAvailable, 1);
    });

    test('freeze earned on 7-streak boundary and capped at 2', () {
      final earned = RewardService.reconcile(
        currentStreak: 6,
        bestStreak: 6,
        freezesAvailable: 1,
        lastActivityDate: today.subtract(const Duration(days: 1)),
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(earned.currentStreak, 7);
      expect(earned.freezesAvailable, 2);

      final capped = RewardService.reconcile(
        currentStreak: 13,
        bestStreak: 13,
        freezesAvailable: 2,
        lastActivityDate: today.subtract(const Duration(days: 1)),
        lastFreezeUsedDate: null,
        hadActivityToday: true,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(capped.currentStreak, 14);
      expect(capped.freezesAvailable, 2);
    });

    test('hadActivityToday false with no history returns 0 streak', () {
      final res = RewardService.reconcile(
        currentStreak: 0,
        bestStreak: 0,
        freezesAvailable: 0,
        lastActivityDate: null,
        lastFreezeUsedDate: null,
        hadActivityToday: false,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 0);
    });

    test('hadActivityToday false with daysSinceLast == 1 is a no-op', () {
      final yesterday = today.subtract(const Duration(days: 1));
      final res = RewardService.reconcile(
        currentStreak: 5,
        bestStreak: 5,
        freezesAvailable: 1,
        lastActivityDate: yesterday,
        lastFreezeUsedDate: null,
        hadActivityToday: false,
        today: today,
        catchUpWeekday: DateTime.sunday,
      );
      expect(res.currentStreak, 5);
      expect(res.freezesAvailable, 1);
    });
  });
}
