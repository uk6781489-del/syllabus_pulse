import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
import '../widgets/streak_strip.dart';
import '../widgets/topic_card.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleTriage(
    BuildContext context,
    StudyProvider provider,
    Topic topic, {
    required String action,
  }) async {
    HapticFeedback.lightImpact();

    TriageFeedback? feedback;
    String message;
    Duration duration = const Duration(seconds: 4);

    if (action == 'done') {
      feedback = await provider.triageDone(topic);
      if (feedback.becomesMastered) {
        message = '🏆 Mastered! +${feedback.coinsAwarded} coins  •  ${topic.topicTitle}';
        duration = const Duration(seconds: 6);
      } else {
        final d = feedback.nextDate == null
            ? 'soon'
            : DateFormat('MMM d').format(feedback.nextDate!);
        message = '+${feedback.coinsAwarded} coins  •  Review $d: ${topic.topicTitle}';
      }
    } else if (action == 'mastered') {
      feedback = await provider.markMastered(topic);
      message = '🏆 Mastered! +${feedback.coinsAwarded} coins  •  ${topic.topicTitle}';
      duration = const Duration(seconds: 6);
    } else if (action == 'partial') {
      feedback = await provider.triagePartial(topic);
      message = '+${feedback.coinsAwarded} coins  •  Partial (tomorrow): ${topic.topicTitle}';
    } else {
      await provider.triageCarryOver(topic);
      message = 'Carried over: ${topic.topicTitle}';
    }

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(message),
        duration: duration,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            HapticFeedback.selectionClick();
            await provider.undoLast();
          },
        ),
      ),
    );
  }

  Future<void> _confirmSkipToday(
    BuildContext context,
    StudyProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Skip today?'),
        content: const Text(
          "Moves today's unfinished topics to tomorrow. No coins are awarded and your streak won't change.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Skip Today'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await provider.skipToday();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Today skipped. Topics moved to tomorrow.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateLabel = DateFormat('EEEE, MMM d').format(provider.todayNormalized);

    final query = _searchQuery.trim().toLowerCase();
    final visibleQueue = query.isEmpty
        ? provider.todayQueue
        : provider.todayQueue
            .where(
              (t) =>
                  t.topicTitle.toLowerCase().contains(query) ||
                  t.chapter.toLowerCase().contains(query) ||
                  t.subject.toLowerCase().contains(query),
            )
            .toList();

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
          if (provider.todayQueue.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.skip_next, size: 18),
              label: const Text('Skip Today'),
              onPressed: () => _confirmSkipToday(context, provider),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search today\'s queue...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.55),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
          const SizedBox(height: 12),
          const StreakStrip(),
          const SizedBox(height: 10),
          _SummaryCard(provider: provider),
          if (provider.isScheduleOverloaded) ...[
            const SizedBox(height: 12),
            _OverloadBanner(requiredDailyNew: provider.requiredDailyNew),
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
                  '${visibleQueue.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!provider.initialized)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Loading...')),
            )
          else if (visibleQueue.isEmpty)
            _EmptyState(
              provider: provider,
              isSearching: query.isNotEmpty,
            )
          else
            ...visibleQueue.map(
              (topic) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TopicCard(
                  topic: topic,
                  onDone: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    action: 'done',
                  ),
                  onPartial: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    action: 'partial',
                  ),
                  onCarryOver: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    action: 'carry',
                  ),
                  onMarkMastered: () => _handleTriage(
                    context,
                    provider,
                    topic,
                    action: 'mastered',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final StudyProvider provider;

  const _SummaryCard({required this.provider});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return FutureBuilder<({int mastered, int total})>(
      future: provider.db.getProgressCounts(),
      builder: (context, snap) {
        final mastered = snap.data?.mastered ?? provider.masteredCount;
        final total = snap.data?.total ?? provider.totalTopicCount;
        final ratio = total == 0 ? 0.0 : mastered / total;
        final pct = (ratio * 100).round();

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
                          '$pct%',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$mastered/$total mastered',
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
                    value: ratio,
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
      },
    );
  }
}

class _OverloadBanner extends StatelessWidget {
  final double requiredDailyNew;

  const _OverloadBanner({required this.requiredDailyNew});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF42300D) : const Color(0xFFFEF3C7);
    final fgColor = isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E);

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
              'You need ${requiredDailyNew.toStringAsFixed(1)} topics/day to finish '
              'before the revision buffer. Consider raising your quota to '
              '${requiredDailyNew.ceil()}.',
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

class _EmptyState extends StatelessWidget {
  final StudyProvider provider;
  final bool isSearching;

  const _EmptyState({
    required this.provider,
    required this.isSearching,
  });

  @override
  Widget build(BuildContext context) {
    if (isSearching) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text('No matching topics in today\'s queue.'),
          ),
        ),
      );
    }

    return FutureBuilder<int>(
      future: provider.db.countAllTopics(),
      builder: (context, snap) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final totalCount = snap.data ?? provider.totalTopicCount;

        if (totalCount == 0) {
          return Card(
            color: colors.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              child: Column(
                children: [
                  Icon(Icons.auto_stories_outlined,
                      size: 48, color: colors.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Welcome to SyllabusPulse',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Load the sample syllabus or import JSON to get started.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => provider.loadSampleSyllabus(),
                        icon: const Icon(Icons.playlist_add_check),
                        label: const Text('Load Sample'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => provider.importTopics(),
                        icon: const Icon(Icons.file_upload_outlined),
                        label: const Text('Import JSON'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        return Card(
          color: colors.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              children: [
                Icon(
                  provider.isTodayCatchUpDay
                      ? Icons.self_improvement
                      : Icons.celebration_outlined,
                  size: 48,
                  color: colors.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  provider.isTodayCatchUpDay
                      ? 'Catch-Up Day'
                      : "You're all caught up",
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  provider.isTodayCatchUpDay
                      ? 'No new micro-topics scheduled today. Review tricky notes or rest up.'
                      : 'Nothing left in today\'s queue. Rest up or pull the next topic early.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final pulled = await provider.studyNextTopicEarly();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text(
                          pulled == null
                              ? 'All topics are mastered or already scheduled.'
                              : 'Pulled "${pulled.topicTitle}" into today.',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.fast_forward_rounded),
                  label: const Text('Study Next Topic Early'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
