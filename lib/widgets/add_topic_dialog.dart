import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../providers/study_provider.dart';

class AddTopicDialog extends StatefulWidget {
  final Topic? existingTopic;

  const AddTopicDialog({super.key, this.existingTopic});

  static Future<void> show(
    BuildContext context, {
    Topic? existingTopic,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => AddTopicDialog(existingTopic: existingTopic),
    );
  }

  @override
  State<AddTopicDialog> createState() => _AddTopicDialogState();
}

class _AddTopicDialogState extends State<AddTopicDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _subjectCtrl;
  late final TextEditingController _chapterCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _notesCtrl;
  late int _yieldLevel;
  bool _saving = false;

  bool get _isEditing => widget.existingTopic != null;

  @override
  void initState() {
    super.initState();
    final t = widget.existingTopic;
    _subjectCtrl = TextEditingController(text: t?.subject ?? '');
    _chapterCtrl = TextEditingController(text: t?.chapter ?? '');
    _titleCtrl = TextEditingController(text: t?.topicTitle ?? '');
    _sourceCtrl = TextEditingController(text: t?.sourceNote ?? '');
    _notesCtrl = TextEditingController(text: t?.notes ?? '');
    _yieldLevel = t?.yieldLevel ?? 2;
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _chapterCtrl.dispose();
    _titleCtrl.dispose();
    _sourceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final provider = context.read<StudyProvider>();
    try {
      if (_isEditing) {
        await provider.editTopic(
          existing: widget.existingTopic!,
          subject: _subjectCtrl.text,
          chapter: _chapterCtrl.text,
          topicTitle: _titleCtrl.text,
          yieldLevel: _yieldLevel,
          sourceNote: _sourceCtrl.text,
          notes: _notesCtrl.text,
        );
      } else {
        await provider.addTopic(
          subject: _subjectCtrl.text,
          chapter: _chapterCtrl.text,
          topicTitle: _titleCtrl.text,
          yieldLevel: _yieldLevel,
          sourceNote: _sourceCtrl.text,
          notes: _notesCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'Edit Micro-Topic' : 'Add Micro-Topic'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _subjectCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'e.g., Pathology',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _chapterCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Chapter',
                  hintText: 'e.g., Cardiovascular System',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _titleCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Topic Title (30–60 min)',
                  hintText: 'e.g., Heart Failure Pathophysiology',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _yieldLevel,
                decoration: const InputDecoration(
                  labelText: 'Yield Level',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('High-Yield')),
                  DropdownMenuItem(value: 2, child: Text('Medium-Yield')),
                  DropdownMenuItem(value: 3, child: Text('Low-Yield')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _yieldLevel = value);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _sourceCtrl,
                decoration: const InputDecoration(
                  labelText: 'Source Pointer (Optional)',
                  hintText: 'Textbook p. 310 or https://...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                maxLines: 3,
                minLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notes (Optional)',
                  hintText: 'Key mnemonics, formulas, or tricky points...',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_isEditing ? 'Save Changes' : 'Add Topic'),
        ),
      ],
    );
  }
}
