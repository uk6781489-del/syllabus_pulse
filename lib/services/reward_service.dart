class StreakUpdate {
  final int currentStreak;
  final int bestStreak;
  final int freezesAvailable;
  final DateTime? lastActivityDate;
  final DateTime? lastFreezeUsedDate;

  const StreakUpdate({
    required this.currentStreak,
    required this.bestStreak,
    required this.freezesAvailable,
    required this.lastActivityDate,
    required this.lastFreezeUsedDate,
  });
}

/// Non-punitive streak + coin reward engine.
class RewardService {
  static const int coinsPartial = 3;
  static const int coinsMasteredBonus = 100;
  static const int maxFreezes = 2;
  static const int freezeEarnEvery = 7;

  static int baseCoinsForDone({
    required int preStage,
    required bool becomesMastered,
  }) {
    final base = switch (preStage) {
      0 => 10,
      1 => 15,
      2 => 20,
      3 => 30,
      _ => 10,
    };
    return becomesMastered ? base + coinsMasteredBonus : base;
  }

  static double streakMultiplier(int currentStreak) {
    if (currentStreak >= 30) return 1.75;
    if (currentStreak >= 14) return 1.50;
    if (currentStreak >= 7) return 1.25;
    if (currentStreak >= 3) return 1.10;
    return 1.00;
  }

  static int finalizeCoins({required int base, required int currentStreak}) =>
      (base * streakMultiplier(currentStreak)).round();

  static StreakUpdate reconcile({
    required int currentStreak,
    required int bestStreak,
    required int freezesAvailable,
    required DateTime? lastActivityDate,
    required DateTime? lastFreezeUsedDate,
    required bool hadActivityToday,
    required DateTime today,
    required int catchUpWeekday,
  }) {
    var newStreak = currentStreak;
    var newBest = bestStreak;
    var newFreezes = freezesAvailable;
    var newLast = lastActivityDate;
    var newFreezeUsed = lastFreezeUsedDate;

    final normalizedToday = DateTime(today.year, today.month, today.day);
    final normalizedLast = lastActivityDate == null
        ? null
        : DateTime(
            lastActivityDate.year,
            lastActivityDate.month,
            lastActivityDate.day,
          );

    if (!hadActivityToday) {
      final last = normalizedLast;
      if (last == null) {
        return StreakUpdate(
          currentStreak: 0,
          bestStreak: bestStreak,
          freezesAvailable: freezesAvailable,
          lastActivityDate: null,
          lastFreezeUsedDate: lastFreezeUsedDate,
        );
      }
      final daysSinceLast = normalizedToday.difference(last).inDays;
      if (daysSinceLast <= 1) {
        return StreakUpdate(
          currentStreak: currentStreak,
          bestStreak: bestStreak,
          freezesAvailable: freezesAvailable,
          lastActivityDate: normalizedLast,
          lastFreezeUsedDate: lastFreezeUsedDate,
        );
      }
      final isCatchUpToday =
          catchUpWeekday != 0 && normalizedToday.weekday == catchUpWeekday;
      if (isCatchUpToday && daysSinceLast == 2) {
        return StreakUpdate(
          currentStreak: currentStreak,
          bestStreak: bestStreak,
          freezesAvailable: freezesAvailable,
          lastActivityDate: normalizedLast,
          lastFreezeUsedDate: lastFreezeUsedDate,
        );
      }
      final missedDays = daysSinceLast - 1;
      if (missedDays <= freezesAvailable) {
        return StreakUpdate(
          currentStreak: currentStreak,
          bestStreak: bestStreak,
          freezesAvailable: freezesAvailable - missedDays,
          lastActivityDate: normalizedLast,
          lastFreezeUsedDate: normalizedToday,
        );
      }
      return StreakUpdate(
        currentStreak: 0,
        bestStreak: bestStreak,
        freezesAvailable: freezesAvailable,
        lastActivityDate: normalizedLast,
        lastFreezeUsedDate: lastFreezeUsedDate,
      );
    }

    final alreadyCountedToday = normalizedLast != null &&
        normalizedLast.year == normalizedToday.year &&
        normalizedLast.month == normalizedToday.month &&
        normalizedLast.day == normalizedToday.day;

    if (!alreadyCountedToday) {
      final last = normalizedLast;
      if (last != null) {
        final gap = normalizedToday.difference(last).inDays;
        if (gap > 1) {
          final isCatchUpYesterday = catchUpWeekday != 0 &&
              normalizedToday.subtract(const Duration(days: 1)).weekday ==
                  catchUpWeekday;
          if (!(isCatchUpYesterday && gap == 2)) {
            final missed = gap - 1;
            if (missed > freezesAvailable) {
              newStreak = 0;
            } else {
              newFreezes = freezesAvailable - missed;
              newFreezeUsed = normalizedToday;
            }
          }
        }
      }
      newStreak += 1;
      newLast = normalizedToday;
      if (newStreak > newBest) newBest = newStreak;
      if (newStreak > 0 &&
          newStreak % freezeEarnEvery == 0 &&
          newFreezes < maxFreezes) {
        newFreezes += 1;
      }
    }

    return StreakUpdate(
      currentStreak: newStreak,
      bestStreak: newBest,
      freezesAvailable: newFreezes,
      lastActivityDate: newLast,
      lastFreezeUsedDate: newFreezeUsed,
    );
  }
}
