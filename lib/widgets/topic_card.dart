import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/database.dart';

class TopicCard extends StatelessWidget {
  final Topic topic;
  final VoidCallback onDone;
  final VoidCallback onPartial;
  final VoidCallback onCarryOver;
  final VoidCallback onMarkMastered;

  const TopicCard({
    super.key,
    required this.topic,
    required this.onDone,
    required this.onPartial,
    required this.onCarryOver,
    required this.onMarkMastered,
  });

  bool _isHttpUrl(String note) {
    final trimmed = note.trim().toLowerCase();
    return trimmed.startsWith('http://') || trimmed.startsWith('https://');
  }

  Future<void> _openSourceUrl(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme) return;

    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not open the external link.'),
        ),
      );
    }
  }

  void _confirmMastered(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Mark as Mastered',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              const Text(
                "Mark as Mastered — you won't see this again in your daily queue.",
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  onMarkMastered();
                },
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Mark as Mastered'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final yieldBarColor = switch (topic.yieldLevel) {
      1 => const Color(0xFF1B7A3E),
      2 => const Color(0xFF8A5A00),
      _ => const Color(0xFF5A5F6B),
    };

    final (yieldLabel, yieldBg, yieldFg) = switch (topic.yieldLevel) {
      1 => ('High', colors.errorContainer, colors.onErrorContainer),
      3 => ('Low', colors.surfaceContainerHighest, colors.onSurfaceVariant),
      _ => ('Med', colors.tertiaryContainer, colors.onTertiaryContainer),
    };

    final stageLabel = topic.status == 1 && topic.revisionStage == 0
        ? 'Partial'
        : switch (topic.revisionStage) {
            1 => 'Review 1',
            2 => 'Review 2',
            3 => 'Review 3',
            _ => 'New',
          };

    final stageBg = topic.revisionStage > 0
        ? colors.secondaryContainer
        : colors.primaryContainer;
    final stageFg = topic.revisionStage > 0
        ? colors.onSecondaryContainer
        : colors.onPrimaryContainer;

    final source = topic.sourceNote?.trim();
    final hasSource = source != null && source.isNotEmpty;
    final sourceIsLink = hasSource && _isHttpUrl(source);

    final notes = topic.notes?.trim();
    final hasNotes = notes != null && notes.isNotEmpty;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: yieldBarColor, width: 4),
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _BadgePill(
                  label: topic.subject,
                  backgroundColor: colors.surfaceContainerHighest,
                  foregroundColor: colors.onSurfaceVariant,
                ),
                _BadgePill(
                  label: yieldLabel,
                  backgroundColor: yieldBg,
                  foregroundColor: yieldFg,
                ),
                _BadgePill(
                  label: stageLabel,
                  backgroundColor: stageBg,
                  foregroundColor: stageFg,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              topic.topicTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              topic.chapter,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (hasSource) ...[
              const SizedBox(height: 10),
              if (sourceIsLink)
                ActionChip(
                  avatar: const Icon(Icons.open_in_new, size: 16),
                  label: Text(
                    source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _openSourceUrl(context, source),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bookmark_outline,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          source,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (hasNotes) ...[
              const SizedBox(height: 6),
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 6),
                  title: Text(
                    'Study notes',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        notes,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onLongPress: () => _confirmMastered(context),
                    child: FilledButton.icon(
                      onPressed: onDone,
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Done'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onPartial,
                    icon: const Icon(Icons.timelapse, size: 18),
                    label: const Text('Partial'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onCarryOver,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    child: const Text('Carry Over'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  const _BadgePill({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
