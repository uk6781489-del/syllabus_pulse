import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/database.dart';

class TopicCard extends StatelessWidget {
  final Topic topic;
  final VoidCallback onDone;
  final VoidCallback onPartial;
  final VoidCallback onCarryOver;

  const TopicCard({
    super.key,
    required this.topic,
    required this.onDone,
    required this.onPartial,
    required this.onCarryOver,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (yieldLabel, yieldBg, yieldFg) = switch (topic.yieldLevel) {
      1 => ('High', colors.errorContainer, colors.onErrorContainer),
      3 => ('Low', colors.surfaceContainerHighest, colors.onSurfaceVariant),
      _ => ('Med', colors.tertiaryContainer, colors.onTertiaryContainer),
    };

    final stageLabel = topic.status == 1 && topic.revisionStage == 0
        ? 'Partial'
        : switch (topic.revisionStage) {
            1 => '3d Review',
            2 => '7d Review',
            3 => '21d Review',
            _ => 'New',
          };

    final stageBg = topic.revisionStage > 0
        ? colors.secondaryContainer
        : colors.primaryContainer;
    final stageFg = topic.revisionStage > 0
        ? colors.onSecondaryContainer
        : colors.onPrimaryContainer;

    final note = topic.sourceNote?.trim();
    final hasNote = note != null && note.isNotEmpty;
    final noteIsLink = hasNote && _isHttpUrl(note);

    return Card(
      child: Padding(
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
            if (hasNote) ...[
              const SizedBox(height: 10),
              if (noteIsLink)
                ActionChip(
                  avatar: const Icon(Icons.open_in_new, size: 16),
                  label: Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => _openSourceUrl(context, note),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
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
                          note,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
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
                  child: FilledButton.icon(
                    onPressed: onDone,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('Done'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 10),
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
