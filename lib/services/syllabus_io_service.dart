import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';

import '../data/database.dart';

class SyllabusIoService {
  const SyllabusIoService();

  /// Opens the Android document picker, parses a JSON syllabus/backup file,
  /// and returns Drift companions ready for batch insertion.
  ///
  /// When [preserveProgress] is `true`, saved `status`, `revisionStage`,
  /// `assignedDate`, and `completedAt` fields are restored.
  Future<List<TopicsCompanion>?> pickAndParseJson({
    bool preserveProgress = false,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );

    if (result == null || result.files.isEmpty) {
      return null;
    }

    final file = result.files.single;
    String rawJson;

    if (file.bytes != null) {
      rawJson = utf8.decode(file.bytes!);
    } else if (file.path != null) {
      rawJson = await File(file.path!).readAsString();
    } else {
      throw const FormatException('Unable to read the selected JSON file.');
    }

    return parseTopicsJson(rawJson, preserveProgress: preserveProgress);
  }

  /// Parses JSON formatted either as a top-level array `[...]` or
  /// as an object containing a `"topics": [...]` array.
  List<TopicsCompanion> parseTopicsJson(
    String rawJson, {
    bool preserveProgress = false,
  }) {
    final decoded = jsonDecode(rawJson);
    final List<dynamic> list;

    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map<String, dynamic> && decoded['topics'] is List) {
      list = decoded['topics'] as List<dynamic>;
    } else {
      throw const FormatException(
        'Expected a JSON array of topics or an object with a "topics" array.',
      );
    }

    final companions = <TopicsCompanion>[];
    for (final item in list) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Each topic entry must be a JSON object.');
      }

      final subject = (item['subject'] as String?)?.trim() ?? '';
      final chapter = (item['chapter'] as String?)?.trim() ?? '';
      final topicTitle = (item['topicTitle'] as String?)?.trim() ?? '';

      if (subject.isEmpty || chapter.isEmpty || topicTitle.isEmpty) {
        throw const FormatException(
          'Every topic requires non-empty "subject", "chapter", and "topicTitle" fields.',
        );
      }

      final rawYield = item['yieldLevel'];
      final yieldLevel = switch (rawYield) {
        int v when v >= 1 && v <= 3 => v,
        String s when s == '1' || s == '2' || s == '3' => int.parse(s),
        _ => 2,
      };

      final sourceRaw = (item['sourceNote'] as String?)?.trim();
      final sourceNote =
          (sourceRaw == null || sourceRaw.isEmpty) ? null : sourceRaw;

      if (preserveProgress) {
        final status = switch (item['status']) {
          int v when v >= 0 && v <= 2 => v,
          _ => 0,
        };
        final revisionStage = switch (item['revisionStage']) {
          int v when v >= 0 && v <= 3 => v,
          _ => 0,
        };
        final assignedRaw = item['assignedDate'];
        final parsedAssigned = assignedRaw is String
            ? DateTime.tryParse(assignedRaw)
            : null;
        final normalizedAssigned = parsedAssigned == null
            ? null
            : AppDatabase.normalizeDate(parsedAssigned);

        final completedRaw = item['completedAt'];
        final completedAt = completedRaw is String
            ? DateTime.tryParse(completedRaw)
            : null;

        companions.add(
          TopicsCompanion.insert(
            subject: subject,
            chapter: chapter,
            topicTitle: topicTitle,
            yieldLevel: Value(yieldLevel),
            sourceNote: Value(sourceNote),
            status: Value(status),
            revisionStage: Value(revisionStage),
            assignedDate: Value(normalizedAssigned),
            completedAt: Value(completedAt),
          ),
        );
      } else {
        companions.add(
          TopicsCompanion.insert(
            subject: subject,
            chapter: chapter,
            topicTitle: topicTitle,
            yieldLevel: Value(yieldLevel),
            sourceNote: Value(sourceNote),
          ),
        );
      }
    }

    return companions;
  }

  /// Exports all current topics to a user-chosen `.json` file via Android SAF.
  Future<String?> exportTopicsToJsonFile(List<Topic> topics) async {
    final payload = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'topics': topics
          .map(
            (t) => {
              'subject': t.subject,
              'chapter': t.chapter,
              'topicTitle': t.topicTitle,
              'yieldLevel': t.yieldLevel,
              'sourceNote': t.sourceNote,
              'status': t.status,
              'revisionStage': t.revisionStage,
              'assignedDate': t.assignedDate?.toIso8601String(),
              'completedAt': t.completedAt?.toIso8601String(),
            },
          )
          .toList(),
    };

    final prettyJson = const JsonEncoder.withIndent('  ').convert(payload);
    final bytes = utf8.encode(prettyJson);

    return FilePicker.platform.saveFile(
      dialogTitle: 'Export SyllabusPulse Backup',
      fileName: 'syllabus_pulse_backup.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: bytes,
    );
  }

  /// 12 realistic multi-subject sample micro-topics for first-run exploration.
  List<TopicsCompanion> buildSampleSyllabus() {
    final items = <(String, String, String, int, String?)>[
      (
        'Pathology',
        'Cardiovascular System',
        'Heart Failure Pathophysiology & Drugs',
        1,
        'Textbook p. 310–322',
      ),
      (
        'Pathology',
        'Cardiovascular System',
        'Ischemic Heart Disease & Myocardial Infarction',
        1,
        'Robbins Ch. 12 • Notes p. 44',
      ),
      (
        'Pathology',
        'Renal System',
        'Nephritic vs Nephrotic Syndromes',
        1,
        'https://en.wikipedia.org/wiki/Nephrotic_syndrome',
      ),
      (
        'Pathology',
        'Renal System',
        'Renal Tubular Acidosis (Types 1, 2 & 4)',
        2,
        'Summary PDF p. 18',
      ),
      (
        'Pharmacology',
        'Autonomic Nervous System',
        'Cholinergic Agonists & Anticholinesterases',
        2,
        'Katzung Ch. 7',
      ),
      (
        'Pharmacology',
        'Autonomic Nervous System',
        'Sympathomimetics & Receptor Selectivity',
        1,
        'Flashcard Deck • ANS Set 2',
      ),
      (
        'Pharmacology',
        'Antimicrobials',
        'Beta-Lactam Antibiotics & Resistance',
        1,
        'https://en.wikipedia.org/wiki/Beta-lactam_antibiotic',
      ),
      (
        'Pharmacology',
        'Antimicrobials',
        'Antifungal Mechanisms & Toxicities',
        3,
        'Review Sheet p. 9',
      ),
      (
        'Microbiology',
        'Bacteriology',
        'Staphylococcus aureus Virulence & MRSA',
        1,
        'Sketchy Notes • Micro p. 12',
      ),
      (
        'Microbiology',
        'Bacteriology',
        'Mycobacterium tuberculosis & Lab Diagnosis',
        2,
        'Textbook p. 185–192',
      ),
      (
        'Physiology',
        'Respiratory System',
        'Oxygen-Hemoglobin Dissociation Curve',
        2,
        'Costanzo Ch. 5 • Video 14m',
      ),
      (
        'Physiology',
        'Respiratory System',
        'Control of Ventilation & Chemoreceptors',
        3,
        'Lecture Slides 20–35',
      ),
    ];

    return items
        .map(
          (e) => TopicsCompanion.insert(
            subject: e.$1,
            chapter: e.$2,
            topicTitle: e.$3,
            yieldLevel: Value(e.$4),
            sourceNote: Value(e.$5),
          ),
        )
        .toList();
  }
}
