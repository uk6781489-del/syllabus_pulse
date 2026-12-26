import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
import '../services/date_utils.dart' as app_date;

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final db = provider.db;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weekAgo = app_date.DateUtils.today().subtract(const Duration(days: 6));

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Statistics',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          StreamBuilder<StreakStateData>(
            stream: db.watchStreakState(),
            builder: (context, snap) {
              final s = snap.data;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Streak',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _StatTile('Current', '${s?.currentStreak ?? 0}d'),
                          _StatTile('Best', '${s?.bestStreak ?? 0}d'),
                          _StatTile('Freezes', '${s?.freezesAvailable ?? 0}'),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          StreamBuilder<int>(
            stream: db.watchCoinBalance(),
            builder: (context, balanceSnap) {
              return StreamBuilder<StreakStateData>(
                stream: db.watchStreakState(),
                builder: (context, stateSnap) {
                  return FutureBuilder<int>(
                    future: db.getCoinsEarnedSince(weekAgo),
                    builder: (context, weekSnap) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Coins',
                                  style: theme.textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  _StatTile('Balance', '${balanceSnap.data ?? 0}'),
                                  _StatTile('Lifetime',
                                      '${stateSnap.data?.lifetimeCoins ?? 0}'),
                                  _StatTile(
                                      'This Week', '${weekSnap.data ?? 0}'),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mastery',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _StatTile('Total', '${provider.totalTopicCount}'),
                      _StatTile('Mastered', '${provider.masteredCount}'),
                      _StatTile('In Review', '${provider.inReviewCount}'),
                      _StatTile('Pending', '${provider.pendingCount}'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          StreamBuilder<List<DailyActivityData>>(
            stream: db.watchRecentActivity(14),
            builder: (context, snap) {
              final rows = snap.data ?? const [];
              final today = app_date.DateUtils.today();
              final byDay = <DateTime, int>{
                for (final r in rows)
                  app_date.DateUtils.normalize(r.date):
                      r.doneCount + r.partialCount,
              };
              final values = List<int>.generate(14, (i) {
                final day = today.subtract(Duration(days: 13 - i));
                return byDay[day] ?? 0;
              });

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Last 14 Days Adherence',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 110,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _AdherenceBarPainter(
                            values: values,
                            barColor: colors.primary,
                            trackColor: colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          FutureBuilder<Map<int, int>>(
            future: db.getMasteredByYield(),
            builder: (context, snap) {
              final map = snap.data ?? const {1: 0, 2: 0, 3: 0};
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mastered by Yield',
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _StatTile('High', '${map[1] ?? 0}'),
                          _StatTile('Medium', '${map[2] ?? 0}'),
                          _StatTile('Low', '${map[3] ?? 0}'),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;

  const _StatTile(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AdherenceBarPainter extends CustomPainter {
  final List<int> values;
  final Color barColor;
  final Color trackColor;

  _AdherenceBarPainter({
    required this.values,
    required this.barColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxVal = values.fold<int>(1, (m, v) => v > m ? v : m);
    final gap = 6.0;
    final barWidth = (size.width - gap * (values.length - 1)) / values.length;
    final trackPaint = Paint()..color = trackColor;
    final barPaint = Paint()..color = barColor;

    for (var i = 0; i < values.length; i++) {
      final left = i * (barWidth + gap);
      final trackRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, barWidth, size.height),
        const Radius.circular(4),
      );
      canvas.drawRRect(trackRect, trackPaint);

      final frac = values[i] / maxVal;
      if (frac > 0) {
        final barHeight = (size.height * frac).clamp(6.0, size.height);
        final barRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - barHeight, barWidth, barHeight),
          const Radius.circular(4),
        );
        canvas.drawRRect(barRect, barPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_AdherenceBarPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.barColor != barColor ||
        oldDelegate.trackColor != trackColor;
  }
}
