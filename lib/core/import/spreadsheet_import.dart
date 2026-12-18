/// Bringing in my old tracker spreadsheet (.xlsx).
///
/// The file is read first and shown to me. Nothing is written until I tick rows
/// and press Import. A row matches a work in the library by its AO3 link or id,
/// then by the same title and author. An empty cell never replaces what I have,
/// and my notes are added to, never lost.
library;

import 'dart:typed_data';

import '../db/dao/work_dao.dart';
import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'xlsx_reader.dart';

/// What will happen to one spreadsheet row.
enum ImportAction { create, update, skip }

/// One line of the spreadsheet, ready to show.
class ImportCandidate {
  const ImportCandidate({
    required this.line,
    required this.title,
    required this.action,
    this.author,
    this.url,
    this.ao3Id,
    this.fandom,
    this.relationship,
    this.notes,
    this.summary,
    this.words,
    this.chapters,
    this.rating,
    this.readingStatus,
    this.dateStarted,
    this.dateFinished,
    this.dateAdded,
    this.matchWorkId,
    this.problem,
  });

  /// The spreadsheet line number, so a problem can be pointed at.
  final int line;
  final String title;
  final String? author;
  final String? url;
  final String? ao3Id;
  final String? fandom;
  final String? relationship;
  final String? notes;
  final String? summary;
  final int? words;
  final int? chapters;
  final int? rating;
  final ReadingStatus? readingStatus;
  final DateTime? dateStarted;
  final DateTime? dateFinished;
  final DateTime? dateAdded;
  final int? matchWorkId;
  final ImportAction action;
  final String? problem;

  bool get canImport => action != ImportAction.skip;
}

/// Everything the preview needs.
class ImportPreview {
  const ImportPreview({required this.rows, required this.headers});

  final List<ImportCandidate> rows;
  final Map<String, String> headers;

  int get createCount =>
      rows.where((ImportCandidate r) => r.action == ImportAction.create).length;
  int get updateCount =>
      rows.where((ImportCandidate r) => r.action == ImportAction.update).length;
  int get skipCount =>
      rows.where((ImportCandidate r) => r.action == ImportAction.skip).length;
  bool get isEmpty => rows.isEmpty;
}

/// What happened.
class ImportOutcome {
  const ImportOutcome({
    this.created = 0,
    this.updated = 0,
    this.problems = const <String>[],
  });

  final int created;
  final int updated;
  final List<String> problems;
}

const Map<String, List<String>> _synonyms = <String, List<String>>{
  'title': <String>['title', 'work', 'story', 'name', 'fic'],
  'author': <String>['author', 'authors', 'writer', 'by'],
  'url': <String>['url', 'link', 'ao3 link', 'address', 'web address'],
  'ao3Id': <String>['ao3 id', 'id', 'work id', 'workid'],
  'fandom': <String>['fandom', 'fandoms', 'fandom name'],
  'relationship': <String>['relationship', 'relationships', 'pairing', 'ship'],
  'notes': <String>['notes', 'note', 'my notes', 'comments', 'thoughts'],
  'summary': <String>['summary', 'description', 'blurb'],
  'words': <String>['words', 'word count', 'wordcount', 'length'],
  'chapters': <String>['chapters', 'chapter count', 'chapters posted'],
  'rating': <String>['rating', 'my rating', 'stars', 'score'],
  'status': <String>['status', 'reading status', 'progress'],
  'started': <String>['date started', 'started', 'start date', 'read from'],
  'finished': <String>['date finished', 'finished', 'finish date', 'date read'],
  'added': <String>['date added', 'added', 'saved', 'date saved'],
};

String _norm(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Finds the header row and maps each known field to a column.
Map<String, int> mapColumns(List<String> header) {
  final Map<String, int> columns = <String, int>{};
  for (int i = 0; i < header.length; i++) {
    final String cell = _norm(header[i]);
    if (cell.isEmpty) {
      continue;
    }
    for (final MapEntry<String, List<String>> entry in _synonyms.entries) {
      if (columns.containsKey(entry.key)) {
        continue;
      }
      if (entry.value
          .any((String word) => cell == word || cell.startsWith('$word '))) {
        columns[entry.key] = i;
      }
    }
  }
  return columns;
}

(bool, int) _findHeader(List<List<String>> rows) {
  for (int i = 0; i < rows.length && i < 10; i++) {
    final Map<String, int> columns = mapColumns(rows[i]);
    if (columns.containsKey('title')) {
      return (true, i);
    }
  }
  return (false, -1);
}

int? _int(String? value) {
  if (value == null) {
    return null;
  }
  final RegExpMatch? match =
      RegExp(r'-?\d+').firstMatch(value.replaceAll(',', ''));
  return match == null ? null : int.tryParse(match.group(0)!);
}

DateTime? _date(String? value) {
  final String text = (value ?? '').trim();
  if (text.isEmpty) {
    return null;
  }
  final DateTime? direct = DateTime.tryParse(text);
  if (direct != null) {
    return direct;
  }
  final RegExpMatch? match =
      RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})$').firstMatch(text);
  if (match == null) {
    return null;
  }
  final List<int> parts = <String?>[
    match.group(1),
    match.group(2),
    match.group(3)
  ].map((String? part) => int.parse(part ?? '0')).toList();
  int year = parts[2];
  if (year < 100) {
    year += 2000;
  }
  return DateTime(year, parts[1], parts[0]);
}

String? _idFromUrl(String? url, String? given) {
  if (given != null && RegExp(r'^\d+$').hasMatch(given.trim())) {
    return given.trim();
  }
  final RegExpMatch? match = RegExp(r'/works/(\d+)').firstMatch(url ?? '');
  return match?.group(1);
}

ReadingStatus? _status(String? text) {
  final String value = _norm(text ?? '');
  if (value.isEmpty) {
    return null;
  }
  for (final ReadingStatus status in ReadingStatus.values) {
    if (_norm(status.label) == value || _norm(status.name) == value) {
      return status;
    }
  }
  if (value.contains('read') && !value.contains('reading')) {
    return ReadingStatus.read;
  }
  if (value.contains('reading') || value.contains('progress')) {
    return ReadingStatus.reading;
  }
  if (value.contains('tbr') ||
      value.contains('to be read') ||
      value.contains('want')) {
    return ReadingStatus.toBeRead;
  }
  if (value.contains('dropped') || value.contains('dnf')) {
    return ReadingStatus.dropped;
  }
  return null;
}

String _titleKey(String title) =>
    _norm(title).replaceAll(RegExp(r'[^a-z0-9 ]'), '');

/// A name and a title are compared without punctuation, so "O'Brien" and
/// "O Brien" are the same author, and a stray comma does not hide a match.
String _authorKey(String author) =>
    _norm(author).replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The importer. Keep one per import.
class SpreadsheetImporter {
  const SpreadsheetImporter({required WorkDao dao}) : _dao = dao;

  final WorkDao _dao;

  /// Reads the workbook and says what each row would do. Writes nothing.
  Future<ImportPreview> preview(List<int> bytes, List<Work> existing) async {
    final SheetData data = readWorkbook(Uint8List.fromList(bytes));
    final (bool found, int headerAt) = _findHeader(data.rows);
    if (!found) {
      return const ImportPreview(
        rows: <ImportCandidate>[],
        headers: <String, String>{},
      );
    }
    final Map<String, int> columns = mapColumns(data.rows[headerAt]);
    final Map<String, String> headers = <String, String>{
      for (final MapEntry<String, int> entry in columns.entries)
        entry.key: data.rows[headerAt][entry.value],
    };

    final Map<String, Work> byAo3Id = <String, Work>{
      for (final Work work in existing)
        if (work.ao3Id != null) work.ao3Id!: work,
    };
    final Map<String, Work> byTitleAuthor = <String, Work>{
      for (final Work work in existing)
        '${_titleKey(work.title)}|${_authorKey(work.authorLine)}': work,
    };

    final List<ImportCandidate> rows = <ImportCandidate>[];
    for (int i = headerAt + 1; i < data.rows.length; i++) {
      final List<String> row = data.rows[i];
      String cell(String key) {
        final int? at = columns[key];
        return at == null || at >= row.length ? '' : row[at].trim();
      }

      final String title = cell('title');
      final String author = cell('author');
      final String url = cell('url');
      final String? ao3Id = _idFromUrl(url.isEmpty ? null : url, cell('ao3Id'));
      if (title.isEmpty && url.isEmpty) {
        continue; // an empty line is not a problem.
      }
      Work? match = ao3Id == null ? null : byAo3Id[ao3Id];
      match ??= byTitleAuthor['${_titleKey(title)}|${_authorKey(author)}'];

      final ImportCandidate candidate = ImportCandidate(
        line: i + 1,
        title: title.isEmpty ? (match?.title ?? url) : title,
        author: author.isEmpty ? null : author,
        url: url.isEmpty ? null : url,
        ao3Id: ao3Id,
        fandom: cell('fandom').isEmpty ? null : cell('fandom'),
        relationship:
            cell('relationship').isEmpty ? null : cell('relationship'),
        notes: cell('notes').isEmpty ? null : cell('notes'),
        summary: cell('summary').isEmpty ? null : cell('summary'),
        words: _int(cell('words')),
        chapters: _int(cell('chapters')),
        rating: _int(cell('rating')),
        readingStatus: _status(cell('status')),
        dateStarted: _date(cell('started')),
        dateFinished: _date(cell('finished')),
        dateAdded: _date(cell('added')),
        matchWorkId: match?.id,
        action: match == null ? ImportAction.create : ImportAction.update,
        problem: title.isEmpty && match == null
            ? 'No title, and no work in the library with this link.'
            : null,
      );
      rows.add(
          candidate.action == ImportAction.create && candidate.problem != null
              ? ImportCandidate(
                  line: candidate.line,
                  title: candidate.title,
                  action: ImportAction.skip,
                  author: candidate.author,
                  url: candidate.url,
                  ao3Id: candidate.ao3Id,
                  problem: candidate.problem,
                )
              : candidate);
    }
    return ImportPreview(rows: rows, headers: headers);
  }

  /// Writes the rows that are ticked. Call [beforeWrite] first for a backup.
  Future<ImportOutcome> apply(
    ImportPreview preview,
    List<Work> existing, {
    Set<int>? chosenLines,
  }) async {
    // Every row is checked before the first write, so a bad line leaves the
    // library exactly as it was.
    final List<String> problems = <String>[];
    final List<ImportCandidate> ready = <ImportCandidate>[];
    for (final ImportCandidate row in preview.rows) {
      if (chosenLines != null && !chosenLines.contains(row.line)) {
        continue;
      }
      if (!row.canImport) {
        continue;
      }
      if (row.title.trim().isEmpty) {
        problems.add('Line ${row.line}: no title.');
        continue;
      }
      ready.add(row);
    }
    if (problems.isNotEmpty) {
      return ImportOutcome(problems: problems);
    }

    final Map<int, Work> byId = <int, Work>{
      for (final Work work in existing)
        if (work.id != null) work.id!: work,
    };
    int created = 0;
    int updated = 0;
    for (final ImportCandidate row in ready) {
      final Work? match =
          row.matchWorkId == null ? null : byId[row.matchWorkId];
      if (match == null) {
        final List<Tag> tags = <Tag>[
          if (row.fandom != null) Tag(name: row.fandom!, kind: TagKind.fandom),
          if (row.relationship != null)
            Tag(name: row.relationship!, kind: TagKind.relationship),
        ];
        await _dao.insert(Work(
          ao3Id: row.ao3Id,
          title: row.title,
          summary: row.summary,
          workUrl: row.url,
          wordCount: row.words,
          chaptersPosted: row.chapters,
          readingStatus: row.readingStatus ?? ReadingStatus.unread,
          personalRating: row.rating,
          dateStarted: row.dateStarted,
          dateFinished: row.dateFinished,
          createdAt: row.dateAdded,
          notes: row.notes,
          authors: <Author>[
            if (row.author != null) Author(name: row.author!),
          ],
          tags: tags,
          importSource: WorkSources.manual,
        ));
        created++;
        continue;
      }

      final Map<String, Object?> fields = <String, Object?>{};
      void put(String column, Object? value) {
        if (value == null) {
          return;
        }
        if (value is String && value.trim().isEmpty) {
          return;
        }
        fields[column] = value;
      }

      final String joinedNotes = <String>[
        if (match.notes != null && match.notes!.trim().isNotEmpty) match.notes!,
        if (row.notes != null && row.notes!.trim().isNotEmpty) row.notes!,
      ].join('\n');
      if (joinedNotes.isNotEmpty && joinedNotes != match.notes) {
        fields['notes'] = joinedNotes;
      }
      put('ao3_id', row.ao3Id);
      put('work_url', row.url);
      put('summary', row.summary);
      put('word_count', row.words);
      put('chapters_posted', row.chapters);
      put('personal_rating', row.rating);
      put('date_started', row.dateStarted?.millisecondsSinceEpoch);
      put('date_finished', row.dateFinished?.millisecondsSinceEpoch);
      if (row.readingStatus != null) {
        put('reading_status', row.readingStatus!.dbValue);
      }
      if (fields.isNotEmpty) {
        await _dao.updateFields(match.id!, fields);
        updated++;
      }
    }
    return ImportOutcome(
        created: created, updated: updated, problems: problems);
  }
}
