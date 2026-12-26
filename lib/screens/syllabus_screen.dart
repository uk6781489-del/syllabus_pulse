import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';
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

  Future<void> _importJson(
    BuildContext context,
    StudyProvider provider, {
    required bool restoreBackup,
  }) async {
    if (restoreBackup && provider.allTopics.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore full backup?'),
          content: const Text(
            'Restoring a backup replaces your current topics and preserves '
            'all saved progress, review stages, and dates.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    try {
      final count = await provider.importSyllabusFromJson(
        restoreBackup: restoreBackup,
      );
      if (!context.mounted) return;
      if (count > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              restoreBackup
                  ? 'Restored $count topics with full study progress.'
                  : 'Imported $count micro-topics and updated schedule.',
            ),
          ),
        );
      }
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

  Future<void> _exportJson(BuildContext context, StudyProvider provider) async {
    if (provider.allTopics.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Add or import topics before exporting.'),
        ),
      );
      return;
    }

    try {
      final path = await provider.exportSyllabus();
      if (!context.mounted || path == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Backup exported successfully.'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Export failed: $e'),
        ),
      );
    }
  }

  Future<void> _confirmAndDeleteTopic(
    BuildContext context,
    StudyProvider provider,
    Topic topic,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete topic?'),
        content: Text('Remove "${topic.topicTitle}" from your syllabus?'),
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
    if (confirmed != true) return;

    final snapshot = await provider.deleteTopic(topic);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Deleted "${topic.topicTitle}".'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => provider.restoreDeletedTopic(snapshot),
        ),
      ),
    );
  }

  Future<void> _loadSample(BuildContext context, StudyProvider provider) async {
    final count = await provider.loadSampleSyllabus();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Loaded $count sample micro-topics.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StudyProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filtered = _filterTopics(provider.allTopics);
    final grouped = _groupBySubjectChapter(filtered);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Syllabus',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Syllabus actions',
            onSelected: (value) async {
              switch (value) {
                case 'import':
                  await _importJson(context, provider, restoreBackup: false);
                case 'restore':
                  await _importJson(context, provider, restoreBackup: true);
                case 'export':
                  await _exportJson(context, provider);
                case 'sample':
                  await _loadSample(context, provider);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.file_upload_outlined),
                  title: Text('Import Syllabus (Fresh)'),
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
                  leading: Icon(Icons.file_download_outlined),
                  title: Text('Export Backup JSON'),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => AddTopicDialog.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Topic'),
      ),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () =>
                      _importJson(context, provider, restoreBackup: false),
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text('Import JSON'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _exportJson(context, provider),
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('Export'),
                ),
                if (provider.allTopics.isEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => _loadSample(context, provider),
                      child: const Text('Sample'),
                    ),
                  ),
                ],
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
                            ? 'Your syllabus is empty. Import a JSON file, load the sample syllabus, or tap Add Topic.'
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
                      final subject = subjectEntry.key;
                      final chapters = subjectEntry.value;
                      final subjectCount = chapters.values
                          .fold<int>(0, (sum, list) => sum + list.length);

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        clipBehavior: Clip.antiAlias,
                        child: ExpansionTile(
                          initiallyExpanded: grouped.length <= 3,
                          shape: const Border(),
                          title: Text(
                            subject,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${chapters.length} chapters • $subjectCount topics',
                          ),
                          children: chapters.entries.map((chapterEntry) {
                            final chapter = chapterEntry.key;
                            final topics = chapterEntry.value;

                            return Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: ExpansionTile(
                                initiallyExpanded: true,
                                shape: const Border(),
                                title: Text(
                                  chapter,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                children: topics.map((topic) {
                                  return _SyllabusTopicTile(
                                    topic: topic,
                                    onEdit: () => AddTopicDialog.show(
                                      context,
                                      existingTopic: topic,
                                    ),
                                    onDelete: () => _confirmAndDeleteTopic(
                                      context,
                                      provider,
                                      topic,
                                    ),
                                  );
                                }).toList(),
                              ),
                            );
                          }).toList(),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, _SyllabusFilter filter) {
    final selected = _activeFilter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _activeFilter = filter),
      ),
    );
  }
}

class _SyllabusTopicTile extends StatelessWidget {
  final Topic topic;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SyllabusTopicTile({
    required this.topic,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final statusText = switch (topic.status) {
      2 => 'Mastered',
      1 => 'Partial',
      _ => switch (topic.revisionStage) {
          1 => '3d Review',
          2 => '7d Review',
          3 => '21d Review',
          _ => 'New',
        },
    };

    final yieldText = switch (topic.yieldLevel) {
      1 => 'High',
      3 => 'Low',
      _ => 'Med',
    };

    final dateText = topic.assignedDate == null
        ? (topic.status == 2 ? 'Completed' : 'Deferred')
        : DateFormat('MMM d').format(topic.assignedDate!);

    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      leading: Icon(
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
          decoration:
              topic.status == 2 ? TextDecoration.lineThrough : TextDecoration.none,
          color: topic.status == 2 ? colors.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text('$yieldText • $statusText • $dateText'),
      trailing: PopupMenuButton<String>(
        onSelected: (value) {
          if (value == 'edit') {
            onEdit();
          } else if (value == 'delete') {
            onDelete();
          }
        },
        itemBuilder: (context) => const [
          PopupMenuItem(
            value: 'edit',
            child: Text('Edit'),
          ),
          PopupMenuItem(
            value: 'delete',
            child: Text('Delete'),
          ),
        ],
      ),
    );
  }
}
