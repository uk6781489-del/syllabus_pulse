import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
import '../services/reward_service.dart';

class StreakStrip extends StatelessWidget {
  const StreakStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<StudyProvider>().db;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<StreakStateData>(
      stream: db.watchStreakState(),
      builder: (context, streakSnap) {
        final state = streakSnap.data;
        final current = state?.currentStreak ?? 0;
        final best = state?.bestStreak ?? 0;
        final freezes = state?.freezesAvailable ?? 0;
        final multiplier = RewardService.streakMultiplier(current);

        return StreamBuilder<int>(
          stream: db.watchCoinBalance(),
          builder: (context, coinSnap) {
            final balance = coinSnap.data ?? 0;

            return Card(
              color: colors.surfaceContainerLow,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Tooltip(
                      message: 'Current streak — best: $best',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🔥', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 4),
                          Text(
                            '$current',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (freezes > 0) ...[
                      const SizedBox(width: 12),
                      Tooltip(
                        message: 'Auto-freezes available',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('❄️', style: TextStyle(fontSize: 15)),
                            const SizedBox(width: 3),
                            Text(
                              '$freezes',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(width: 12),
                    Tooltip(
                      message: 'Coin balance',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🪙', style: TextStyle(fontSize: 15)),
                          const SizedBox(width: 4),
                          Text(
                            '$balance',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (multiplier > 1.0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '×${multiplier.toStringAsFixed(2)} bonus',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
