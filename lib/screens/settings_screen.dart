import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../main.dart';
import '../models/schedule_settings.dart';
import '../providers/study_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  double? _localBuffer;

  Future<void> _showExamDateQuickPicker(
    BuildContext context,
    StudyProvider provider,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Target Exam Date',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('A week from today'),
                    onPressed: () => Navigator.of(ctx)
                        .pop(today.add(const Duration(days: 7))),
                  ),
                  ActionChip(
                    label: const Text('A month from today'),
                    onPressed: () => Navigator.of(ctx)
                        .pop(today.add(const Duration(days: 30))),
                  ),
                  ActionChip(
                    label: const Text('3 months from today'),
                    onPressed: () => Navigator.of(ctx)
                        .pop(today.add(const Duration(days: 90))),
                  ),
                  ActionChip(
                    label: const Text('Custom…'),
                    onPressed: () async {
                      final cal = await showDatePicker(
                        context: ctx,
                        initialDate: provider.settings.examDate.isBefore(today)
                            ? today.add(const Duration(days: 1))
                            : provider.settings.examDate,
                        firstDate: today,
                        lastDate: today.add(const Duration(days: 365 * 3)),
                      );
                      if (cal != null && ctx.mounted) {
                        Navigator.of(ctx).pop(cal);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (picked != null) {
      await provider.updateSettings(
        provider.settings.copyWith(examDate: picked),
        affectsNotifications: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final settings = provider.settings;
    final themeController = ThemeController.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayBuffer = _localBuffer ?? settings.revisionBufferPercent;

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
          const _SectionLabel('Appearance'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('System'),
                    icon: Icon(Icons.brightness_auto_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: {themeController.themeMode},
                onSelectionChanged: (selected) {
                  themeController.onThemeModeChanged(selected.first);
                },
              ),
            ),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Study Schedule'),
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
                  onTap: () => _showExamDateQuickPicker(context, provider),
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
                                  affectsNotifications: false,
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
                                  affectsNotifications: false,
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
                          affectsNotifications: true,
                        );
                      }
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Review Interval Preset',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ReviewPreset>(
                          segments: const [
                            ButtonSegment(
                              value: ReviewPreset.intensive,
                              label: Text('2/5/14'),
                            ),
                            ButtonSegment(
                              value: ReviewPreset.default_,
                              label: Text('3/7/21'),
                            ),
                            ButtonSegment(
                              value: ReviewPreset.relaxed,
                              label: Text('5/10/30'),
                            ),
                          ],
                          selected: {settings.reviewPreset},
                          onSelectionChanged: (selected) {
                            provider.updateSettings(
                              settings.copyWith(reviewPreset: selected.first),
                              recalculate: false,
                              affectsNotifications: false,
                            );
                          },
                        ),
                      ),
                    ],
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
                          const Expanded(child: Text('Revision Buffer')),
                          Text(
                            '${(displayBuffer * 100).round()}%',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: displayBuffer,
                        min: 0.10,
                        max: 0.40,
                        divisions: 6,
                        label: '${(displayBuffer * 100).round()}%',
                        onChanged: (value) {
                          setState(() => _localBuffer = value);
                        },
                        onChangeEnd: (value) async {
                          setState(() => _localBuffer = null);
                          await provider.updateSettings(
                            settings.copyWith(revisionBufferPercent: value),
                            recalculate: true,
                            affectsNotifications: false,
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
          const _SectionLabel('Daily Notifications'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.schedule_outlined),
              title: const Text('Daily Notification Time'),
              subtitle: const Text('Tap bell icon to send a test alert'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    settings.notificationTime.format(context),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Send Test Notification',
                    icon: const Icon(Icons.notifications_active),
                    onPressed: () async {
                      await provider.sendTestNotification();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text('Test notification sent.'),
                        ),
                      );
                    },
                  ),
                ],
              ),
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
                    affectsNotifications: true,
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Rewards'),
          StreamBuilder<StreakStateData>(
            stream: provider.db.watchStreakState(),
            builder: (context, snap) {
              final state = snap.data;
              return Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Text('🪙', style: TextStyle(fontSize: 20)),
                      title: const Text('Lifetime Coins Earned'),
                      trailing: Text(
                        '${state?.lifetimeCoins ?? 0}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Text('🔥', style: TextStyle(fontSize: 20)),
                      title: const Text('Best Streak'),
                      trailing: Text(
                        '${state?.bestStreak ?? 0} days',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8, bottom: 4),
                        child: TextButton(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Reset streak & coins?'),
                                content: const Text(
                                  'This resets your coin ledger, daily activity, and streak state to zero.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(true),
                                    child: const Text('Reset'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) {
                              await provider.resetRewards();
                            }
                          },
                          child: const Text('Reset Streak & Coins'),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
          const _SectionLabel('Battery Tip'),
          Card(
            color: colors.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'For reliable morning alerts on Android:\n'
                'Settings → Apps → SyllabusPulse → App battery usage → Unrestricted.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSecondaryContainer,
                  height: 1.4,
                ),
              ),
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
