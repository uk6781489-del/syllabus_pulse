import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/study_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  double? _bufferPreview;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final settings = provider.settings;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayBuffer = _bufferPreview ?? settings.revisionBufferPercent;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _SectionLabel('Study Schedule'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('Target Exam Date'),
                  subtitle: Text(
                    DateFormat('EEEE, MMM d, yyyy').format(settings.examDate),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: settings.examDate.isBefore(now)
                          ? now.add(const Duration(days: 1))
                          : settings.examDate,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 365 * 3)),
                    );
                    if (picked != null) {
                      await provider.updateSettings(
                        settings.copyWith(examDate: picked),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.layers_outlined),
                  title: const Text('Daily New Topic Quota'),
                  subtitle: Text(
                    'Up to ${settings.dailyNewTopicCap} new micro-topics per day',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.outlined(
                        onPressed: settings.dailyNewTopicCap > 1
                            ? () => provider.updateSettings(
                                  settings.copyWith(
                                    dailyNewTopicCap:
                                        settings.dailyNewTopicCap - 1,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.remove, size: 18),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '${settings.dailyNewTopicCap}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: settings.dailyNewTopicCap < 6
                            ? () => provider.updateSettings(
                                  settings.copyWith(
                                    dailyNewTopicCap:
                                        settings.dailyNewTopicCap + 1,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.add, size: 18),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.replay_outlined),
                  title: const Text('Daily Review Quota'),
                  subtitle: Text(
                    'Stagger excess reviews past ${settings.dailyReviewCap}/day',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.outlined(
                        onPressed: settings.dailyReviewCap > 1
                            ? () => provider.updateSettings(
                                  settings.copyWith(
                                    dailyReviewCap:
                                        settings.dailyReviewCap - 1,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.remove, size: 18),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '${settings.dailyReviewCap}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        onPressed: settings.dailyReviewCap < 8
                            ? () => provider.updateSettings(
                                  settings.copyWith(
                                    dailyReviewCap:
                                        settings.dailyReviewCap + 1,
                                  ),
                                )
                            : null,
                        icon: const Icon(Icons.add, size: 18),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.weekend_outlined),
                  title: const Text('Weekly Catch-Up Day'),
                  subtitle: const Text(
                    'No new topics scheduled on this weekday',
                  ),
                  trailing: DropdownButton<int>(
                    value: settings.catchUpWeekday,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('None')),
                      DropdownMenuItem(
                          value: DateTime.monday, child: Text('Monday')),
                      DropdownMenuItem(
                          value: DateTime.tuesday, child: Text('Tuesday')),
                      DropdownMenuItem(
                          value: DateTime.wednesday, child: Text('Wednesday')),
                      DropdownMenuItem(
                          value: DateTime.thursday, child: Text('Thursday')),
                      DropdownMenuItem(
                          value: DateTime.friday, child: Text('Friday')),
                      DropdownMenuItem(
                          value: DateTime.saturday, child: Text('Saturday')),
                      DropdownMenuItem(
                          value: DateTime.sunday, child: Text('Sunday')),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        provider.updateSettings(
                          settings.copyWith(catchUpWeekday: value),
                        );
                      }
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield_outlined, size: 22),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              'Revision Buffer',
                              style: theme.textTheme.bodyLarge,
                            ),
                          ),
                          Text(
                            '${(displayBuffer * 100).round()}%',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Reserves the final ${(displayBuffer * 100).round()}% of days strictly for spaced repetition.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Slider(
                        value: displayBuffer,
                        min: 0.10,
                        max: 0.40,
                        divisions: 6,
                        label: '${(displayBuffer * 100).round()}%',
                        onChanged: (value) {
                          setState(() => _bufferPreview = value);
                        },
                        onChangeEnd: (value) async {
                          setState(() => _bufferPreview = null);
                          await provider.updateSettings(
                            settings.copyWith(revisionBufferPercent: value),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel('Daily Notifications'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Morning Notification Time'),
                  subtitle: Text(settings.notificationTime.format(context)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: settings.notificationTime,
                    );
                    if (picked != null) {
                      await provider.updateSettings(
                        settings.copyWith(
                          notificationHour: picked.hour,
                          notificationMinute: picked.minute,
                        ),
                        recalculate: false,
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.send_outlined),
                  title: const Text('Send Test Notification'),
                  subtitle: Text(
                    provider.notificationsEnabled
                        ? 'Preview how morning alerts appear on your lock screen.'
                        : 'Notifications are currently blocked—tap to request permission.',
                  ),
                  onTap: () async {
                    await provider.sendTestNotification();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text('Test notification dispatched.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            color: colors.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.battery_saver_outlined,
                    color: colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reliable Background Alerts',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'SyllabusPulse uses battery-friendly inexact alarms without special Play permissions. '
                          'For the most reliable morning delivery on Android:\n'
                          'Open Settings → Apps → SyllabusPulse → App battery usage → select Unrestricted.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSecondaryContainer,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionLabel('Data'),
          Card(
            child: ListTile(
              leading: Icon(Icons.delete_forever_outlined, color: colors.error),
              title: Text(
                'Clear All Syllabus Data',
                style: TextStyle(color: colors.error),
              ),
              subtitle: const Text('Removes all topics and cancels notifications.'),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Clear all data?'),
                    content: const Text(
                      'This permanently deletes all stored micro-topics and clears scheduled alerts.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.error,
                          foregroundColor: colors.onError,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: const Text('Clear All'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await provider.clearAllData();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      behavior: SnackBarBehavior.floating,
                      content: Text('All syllabus data cleared.'),
                    ),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
