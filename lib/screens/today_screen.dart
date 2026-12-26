import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
import '../widgets/topic_card.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key});

  Future<void> _handleTriage(
    BuildContext context,
    StudyProvider provider,
    Topic topic,
    String Function(TriageActionResult result) messageBuilder,
    Future<TriageActionResult> Function() action,
  ) async {
    HapticFeedback.lightImpact();
    final result = await action();

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(messageBuilder(result)),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            HapticFeedback.selectionClick();
            await provider.restoreUndoSnapshot(result.snapshot);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateLabel = DateFormat('EEEE, MMM d').format(provider.todayNormalized);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SyllabusPulse',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              dateLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (provider.isBusy)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SummaryHeaderCard(provider: provider),
          if (!provider.notificationsEnabled && provider.totalTopicCount > 0) ...[
            const SizedBox(height: 12),
            _NotificationPermissionBanner(
              onEnable: () => provider.requestNotificationPermission(),
            ),
          ],
          if (provider.isScheduleOverloaded || provider.hasReviewOverflow) ...[
            const SizedBox(height: 12),
            _OverloadBanner(
              dailyNewCap: provider.settings.dailyNewTopicCap,
              dailyReviewCap: provider.settings.dailyReviewCap,
              newOverloaded: provider.isScheduleOverloaded,
              reviewOverflow: provider.hasReviewOverflow,
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Text(
                "Today's Queue",
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${provider.todayQueue.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (provider.totalTopicCount == 0)
            _FirstRunEmptyCard(
              onLoadSample: () async {
                final count = await provider.loadSampleSyllabus();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text('Loaded $count sample micro-topics.'),
                  ),
                );
              },
            )
          else if (provider.todayQueue.isEmpty)
            _QueueCompleteCard(
              isCatchUpDay: provider.isTodayCatchUpDay,
              onPullNext: () async {
                final pulled = await provider.studyNextTopicEarly();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    behavior: SnackBarBehavior.floating,
                    content: Text(
                      pulled == null
                          ? 'All topics are either mastered or scheduled for review.'
                          : 'Pulled "${pulled.topicTitle}" into today.',
                    ),
                  ),
                );
              },
            )
          else
            ...provider.todayQueue.map(
              (topic) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TopicCard(
                  topic: topic,
                  onDone: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    (res) {
                      if (res.scheduledDate == null) {
                        return 'Mastered: ${topic.topicTitle}';
                      }
                      final d = DateFormat('MMM d').format(res.scheduledDate!);
                      return 'Review set for $d: ${topic.topicTitle}';
                    },
                    () => provider.markTopicDone(topic),
                  ),
                  onPartial: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    (res) {
                      final d = res.scheduledDate != null
                          ? DateFormat('EEE, MMM d').format(res.scheduledDate!)
                          : 'next study day';
                      return 'Marked Partial ($d): ${topic.topicTitle}';
                    },
                    () => provider.markTopicPartial(topic),
                  ),
                  onCarryOver: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    (_) => 'Carried over smoothly: ${topic.topicTitle}',
                    () => provider.carryOverTopic(topic),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryHeaderCard extends StatelessWidget {
  final StudyProvider provider;

  const _SummaryHeaderCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final progressPct = (provider.completionProgress * 100).round();

    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${provider.daysUntilExam} days left',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                      Text(
                        'Exam: ${DateFormat('MMM d, yyyy').format(provider.settings.examDate)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$progressPct%',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${provider.masteredCount}/${provider.totalTopicCount} mastered',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: provider.completionProgress,
                minHeight: 8,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Panic Mode',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('High-Yield & Reviews Only'),
              value: provider.settings.panicMode,
              onChanged: (value) async {
                HapticFeedback.selectionClick();
                await provider.togglePanicMode(value);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationPermissionBanner extends StatelessWidget {
  final VoidCallback onEnable;

  const _NotificationPermissionBanner({required this.onEnable});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.primaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.notifications_outlined, color: colors.onPrimaryContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Enable alerts to see your daily topics on the lock screen.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onPrimaryContainer,
                    ),
              ),
            ),
            TextButton(
              onPressed: onEnable,
              child: const Text('Enable'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverloadBanner extends StatelessWidget {
  final int dailyNewCap;
  final int dailyReviewCap;
  final bool newOverloaded;
  final bool reviewOverflow;

  const _OverloadBanner({
    required this.dailyNewCap,
    required this.dailyReviewCap,
    required this.newOverloaded,
    required this.reviewOverflow,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF42300D) : const Color(0xFFFEF3C7);
    final fgColor = isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E);

    final parts = <String>[];
    if (newOverloaded) {
      parts.add(
        'New topics exceed your daily cap of $dailyNewCap before the revision buffer.',
      );
    }
    if (reviewOverflow) {
      parts.add(
        'Some reviews were staggered past your daily review cap of $dailyReviewCap.',
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fgColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.speed_outlined, color: fgColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Pacing tip: ${parts.join(' ')}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: fgColor,
                    height: 1.35,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueCompleteCard extends StatelessWidget {
  final bool isCatchUpDay;
  final VoidCallback onPullNext;

  const _QueueCompleteCard({
    required this.isCatchUpDay,
    required this.onPullNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Icon(
              isCatchUpDay ? Icons.self_improvement : Icons.celebration_outlined,
              size: 48,
              color: colors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              isCatchUpDay ? 'Catch-Up Day' : 'All Clear for Today',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              isCatchUpDay
                  ? 'No new micro-topics scheduled today. Review tricky notes or rest up.'
                  : 'You finished everything scheduled for today. Rest well or get ahead by one topic.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: onPullNext,
              icon: const Icon(Icons.fast_forward_rounded),
              label: const Text('Study Next Topic Early'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FirstRunEmptyCard extends StatelessWidget {
  final VoidCallback onLoadSample;

  const _FirstRunEmptyCard({required this.onLoadSample});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      color: colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Icon(Icons.auto_stories_outlined, size: 48, color: colors.primary),
            const SizedBox(height: 12),
            Text(
              'No Syllabus Loaded Yet',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Import a JSON syllabus in the Syllabus tab, add custom micro-topics, '
              'or explore immediately with 12 sample topics.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onLoadSample,
              icon: const Icon(Icons.playlist_add_check),
              label: const Text('Load Sample Syllabus'),
            ),
          ],
        ),
      ),
    );
  }
}
