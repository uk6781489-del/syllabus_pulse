import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
import '../services/date_utils.dart' as app_date;
import '../widgets/add_topic_dialog.dart';

enum _SyllabusFilter { all, highYield, pending, inReview, mastered }

class SyllabusScreen extends StatefulWidget {
  const SyllabusScreen({super.key});

  @override
  State<SyllabusScreen> createState() => _SyllabusScreenState();
}

class _SyllabusScreenState extends State<SyllabusScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _SyllabusFilter _activeFilter = _SyllabusFilter.all;
  final Set<int> _selectedIds = <int>{};

  bool get _inSelectionMode => _selectedIds.isNotEmpty;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Topic> _filterTopics(List<Topic> topics) {
    final query = _searchQuery.trim().toLowerCase();

    return topics.where((t) {
      final matchesFilter = switch (_activeFilter) {
        _SyllabusFilter.all => true,
        _SyllabusFilter.highYield => t.yieldLevel == 1,
        _SyllabusFilter.pending => t.status != 2 && t.revisionStage == 0,
        _SyllabusFilter.inReview => t.status != 2 && t.revisionStage > 0,
        _SyllabusFilter.mastered => t.status == 2,
      };
      if (!matchesFilter) return false;

      if (query.isEmpty) return true;
      return t.topicTitle.toLowerCase().contains(query) ||
          t.chapter.toLowerCase().contains(query) ||
          t.subject.toLowerCase().contains(query) ||
          (t.sourceNote?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  Map<String, Map<String, List<Topic>>> _groupBySubjectChapter(
    List<Topic> topics,
  ) {
    final grouped = <String, Map<String, List<Topic>>>{};
    for (final topic in topics) {
      grouped
          .putIfAbsent(topic.subject, () => <String, List<Topic>>{})
          .putIfAbsent(topic.chapter, () => <Topic>[])
          .add(topic);
    }
    return grouped;
  }

  Future<bool> _confirmDeleteDialog(BuildContext context, String title) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete topic?'),
        content: Text('Remove "$title" from your syllabus?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _importJson(
    BuildContext context,
    StudyProvider provider, {
    required bool restoreBackup,
  }) async {
    try {
      final count = await provider.importTopics(restoreBackup: restoreBackup);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            count == 0
                ? 'No new topics added (duplicates skipped).'
                : restoreBackup
                    ? 'Restored $count topics with saved progress.'
                    : 'Imported $count micro-topics.',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Import failed: $e'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filtered = _filterTopics(provider.allTopics);
    final grouped = _groupBySubjectChapter(filtered);

    return Scaffold(
      appBar: _inSelectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _selectedIds.clear()),
              ),
              title: Text('${_selectedIds.length} selected'),
            )
          : AppBar(
              title: const Text(
                'Syllabus',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              actions: [
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    switch (value) {
                      case 'import':
                        await _importJson(context, provider,
                            restoreBackup: false);
                      case 'restore':
                        await _importJson(context, provider,
                            restoreBackup: true);
                      case 'export':
                        await provider.exportSyllabus();
                      case 'sample':
                        final count = await provider.loadSampleSyllabus();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            content: Text(
                              count == 0
                                  ? 'Sample topics are already loaded.'
                                  : 'Loaded $count sample topics.',
                            ),
                          ),
                        );
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'import',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.file_upload_outlined),
                        title: Text('Import Syllabus JSON'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'restore',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.restore),
                        title: Text('Restore Full Backup'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'export',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.share_outlined),
                        title: Text('Export & Share JSON'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'sample',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.playlist_add_check),
                        title: Text('Load Sample Syllabus'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
      floatingActionButton: _inSelectionMode
          ? null
          : FloatingActionButton.extended(
              onPressed: () => AddTopicDialog.show(context),
              icon: const Icon(Icons.add),
              label: const Text('Add Topic'),
            ),
      bottomNavigationBar: _inSelectionMode
          ? SafeArea(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  border:
                      Border(top: BorderSide(color: colors.outlineVariant)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final ids = Set<int>.of(_selectedIds);
                        setState(() => _selectedIds.clear());
                        await provider.bulkDelete(ids);
                      },
                      icon: Icon(Icons.delete_outline, color: colors.error),
                      label: Text('Delete',
                          style: TextStyle(color: colors.error)),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final ids = Set<int>.of(_selectedIds);
                        setState(() => _selectedIds.clear());
                        await provider.bulkMarkMastered(ids);
                      },
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Mark Mastered'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final ids = Set<int>.of(_selectedIds);
                        setState(() => _selectedIds.clear());
                        await provider.bulkMoveToToday(ids);
                      },
                      icon: const Icon(Icons.today_outlined),
                      label: const Text('Move to Today'),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchBar(
              controller: _searchController,
              hintText: 'Search subject, chapter, topic, or note...',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor: WidgetStatePropertyAll(
                colors.surfaceContainerHighest.withValues(alpha: 0.6),
              ),
              trailing: _searchQuery.isNotEmpty
                  ? [
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                    ]
                  : null,
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _buildFilterChip('All', _SyllabusFilter.all),
                _buildFilterChip('High-Yield', _SyllabusFilter.highYield),
                _buildFilterChip('Pending', _SyllabusFilter.pending),
                _buildFilterChip('In Review', _SyllabusFilter.inReview),
                _buildFilterChip('Mastered', _SyllabusFilter.mastered),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        provider.allTopics.isEmpty
                            ? 'Your syllabus is empty. Tap Add Topic or import JSON.'
                            : 'No topics match your current search and filter.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: grouped.entries.map((subjectEntry) {
                      return _SubjectSection(
                        subject: subjectEntry.key,
                        chapters: subjectEntry.value,
                        selectedIds: _selectedIds,
                        inSelectionMode: _inSelectionMode,
                        onToggleSelect: (id) {
                          setState(() {
                            if (_selectedIds.contains(id)) {
                              _selectedIds.remove(id);
                            } else {
                              _selectedIds.add(id);
                            }
                          });
                        },
                        onConfirmDelete: (topic) =>
                            _confirmDeleteDialog(context, topic.topicTitle),
                        onDelete: (topic) => provider.deleteTopic(topic.id),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, _SyllabusFilter filter) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: _activeFilter == filter,
        onSelected: (_) => setState(() => _activeFilter = filter),
      ),
    );
  }
}

class _SubjectSection extends StatefulWidget {
  final String subject;
  final Map<String, List<Topic>> chapters;
  final Set<int> selectedIds;
  final bool inSelectionMode;
  final ValueChanged<int> onToggleSelect;
  final Future<bool> Function(Topic topic) onConfirmDelete;
  final Future<void> Function(Topic topic) onDelete;

  const _SubjectSection({
    required this.subject,
    required this.chapters,
    required this.selectedIds,
    required this.inSelectionMode,
    required this.onToggleSelect,
    required this.onConfirmDelete,
    required this.onDelete,
  });

  @override
  State<_SubjectSection> createState() => _SubjectSectionState();
}

class _SubjectSectionState extends State<_SubjectSection> {
  // Collapsed by default per v1.1 spec.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subjectCount = widget.chapters.values
        .fold<int>(0, (sum, list) => sum + list.length);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: _expanded,
        onExpansionChanged: (v) => setState(() => _expanded = v),
        shape: const Border(),
        title: Text(
          widget.subject,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${widget.chapters.length} chapters • $subjectCount topics'),
        children: widget.chapters.entries.map((chapterEntry) {
          return Padding(
            padding: const EdgeInsets.only(left: 12),
            child: ExpansionTile(
              initiallyExpanded: true,
              shape: const Border(),
              title: Text(
                chapterEntry.key,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              children: chapterEntry.value.map((topic) {
                return _TopicRow(
                  topic: topic,
                  selected: widget.selectedIds.contains(topic.id),
                  inSelectionMode: widget.inSelectionMode,
                  onTap: () {
                    if (widget.inSelectionMode) {
                      widget.onToggleSelect(topic.id);
                    } else {
                      AddTopicDialog.show(context, existingTopic: topic);
                    }
                  },
                  onLongPress: () => widget.onToggleSelect(topic.id),
                  onConfirmDelete: () => widget.onConfirmDelete(topic),
                  onDelete: () => widget.onDelete(topic),
                );
              }).toList(),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  final Topic topic;
  final bool selected;
  final bool inSelectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Future<bool> Function() onConfirmDelete;
  final Future<void> Function() onDelete;

  const _TopicRow({
    required this.topic,
    required this.selected,
    required this.inSelectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onConfirmDelete,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final statusText = switch (topic.status) {
      2 => 'Mastered',
      1 => 'Partial',
      _ => switch (topic.revisionStage) {
          1 => 'Review 1',
          2 => 'Review 2',
          3 => 'Review 3',
          _ => 'New',
        },
    };

    final yieldText = switch (topic.yieldLevel) {
      1 => 'High',
      3 => 'Low',
      _ => 'Med',
    };

    final dateText = topic.assignedDayEpoch == null
        ? (topic.status == 2 ? 'Completed' : 'Unscheduled')
        : DateFormat('MMM d')
            .format(app_date.DateUtils.fromEpochDay(topic.assignedDayEpoch!));

    return Dismissible(
      key: ValueKey('topic_${topic.id}'),
      direction: inSelectionMode
          ? DismissDirection.none
          : DismissDirection.endToStart,
      background: Container(
        color: colors.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete_outline, color: colors.onError),
      ),
      confirmDismiss: (_) => onConfirmDelete(),
      onDismissed: (_) => onDelete(),
      child: ListTile(
        dense: true,
        selected: selected,
        onTap: onTap,
        onLongPress: onLongPress,
        leading: inSelectionMode
            ? Checkbox(
                value: selected,
                onChanged: (_) => onLongPress(),
              )
            : Icon(
                topic.status == 2
                    ? Icons.check_circle
                    : topic.revisionStage > 0
                        ? Icons.replay_circle_filled
                        : Icons.radio_button_unchecked,
                color: topic.status == 2
                    ? colors.primary
                    : topic.revisionStage > 0
                        ? colors.tertiary
                        : colors.outline,
              ),
        title: Text(
          topic.topicTitle,
          style: TextStyle(
            decoration: topic.status == 2
                ? TextDecoration.lineThrough
                : TextDecoration.none,
            color: topic.status == 2 ? colors.onSurfaceVariant : null,
          ),
        ),
        subtitle: Text('$yieldText • $statusText • $dateText'),
        trailing: inSelectionMode
            ? null
            : IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () async {
                  final ok = await onConfirmDelete();
                  if (ok) await onDelete();
                },
              ),
      ),
    );
  }
}
