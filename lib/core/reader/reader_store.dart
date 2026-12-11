/// My place in each story, and the marks I leave in it.
///
/// A place is saved after every page turn, so closing the app never loses it. A
/// mark is a bookmark (a place), a highlight (a piece of text) or a quote (a
/// highlight with a note). Nothing here is sent anywhere.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// What kind of mark this is.
enum MarkKind {
  bookmark('Bookmark'),
  highlight('Highlight');

  const MarkKind(this.label);

  final String label;

  static MarkKind fromDb(Object? value) {
    for (final MarkKind kind in MarkKind.values) {
      if (kind.name == value?.toString()) {
        return kind;
      }
    }
    return MarkKind.highlight;
  }
}

class ReadingPosition {
  const ReadingPosition({
    required this.workId,
    this.chapterIndex = 0,
    this.paragraphIndex = 0,
    this.scrollOffset = 0,
    this.percent = 0,
    this.updatedAt,
  });

  final int workId;
  final int chapterIndex;

  /// The paragraph I am at, used when the page cannot be measured.
  final int paragraphIndex;

  /// How far down the chapter I am, in pixels.
  final double scrollOffset;

  /// How far through the whole work I am, from 0 to 1.
  final double percent;

  final DateTime? updatedAt;

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'work_id': workId,
      'chapter_index': chapterIndex,
      'paragraph_index': paragraphIndex,
      'scroll_offset': scrollOffset,
      'percent': percent,
      'scrollable': 1,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
  }

  static ReadingPosition fromMap(Map<String, Object?> map) {
    return ReadingPosition(
      workId: (map['work_id'] as num?)?.toInt() ?? 0,
      chapterIndex: (map['chapter_index'] as num?)?.toInt() ?? 0,
      paragraphIndex: (map['paragraph_index'] as num?)?.toInt() ?? 0,
      scrollOffset: (map['scroll_offset'] as num?)?.toDouble() ?? 0,
      percent: (map['percent'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// A bookmark or a highlight in one story.
class ReaderMark {
  const ReaderMark({
    this.id,
    required this.workId,
    required this.kind,
    required this.chapterIndex,
    required this.text,
    this.paragraphIndex,
    this.startOffset,
    this.endOffset,
    this.note,
    this.createdAt,
    this.updatedAt,
    this.workTitle,
    this.chapterTitle,
  });

  final int? id;
  final int workId;
  final MarkKind kind;
  final int chapterIndex;

  /// The marked text. For a bookmark this is a short piece of the paragraph
  /// where I stopped, so the list means something.
  final String text;

  final int? paragraphIndex;
  final int? startOffset;
  final int? endOffset;

  /// My own note, for a quote.
  final String? note;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Filled in by the quote list, which reads several stories at once.
  final String? workTitle;
  final String? chapterTitle;

  bool get isQuote =>
      kind == MarkKind.highlight && (note ?? '').trim().isNotEmpty;

  Map<String, Object?> toMap() {
    final int now = DateTime.now().millisecondsSinceEpoch;
    return <String, Object?>{
      if (id != null) 'id': id,
      'work_id': workId,
      'kind': kind.name,
      'chapter_index': chapterIndex,
      'paragraph_index': paragraphIndex,
      'start_offset': startOffset,
      'end_offset': endOffset,
      'text': text,
      'note': note,
      'created_at': createdAt?.millisecondsSinceEpoch ?? now,
      'updated_at': now,
    };
  }

  static DateTime? _date(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return null;
  }

  static ReaderMark fromMap(Map<String, Object?> map) {
    return ReaderMark(
      id: (map['id'] as num?)?.toInt(),
      workId: (map['work_id'] as num?)?.toInt() ?? 0,
      kind: MarkKind.fromDb(map['kind']),
      chapterIndex: (map['chapter_index'] as num?)?.toInt() ?? 0,
      paragraphIndex: (map['paragraph_index'] as num?)?.toInt(),
      startOffset: (map['start_offset'] as num?)?.toInt(),
      endOffset: (map['end_offset'] as num?)?.toInt(),
      text: (map['text'] as String?) ?? '',
      note: map['note'] as String?,
      createdAt: _date(map['created_at']),
      updatedAt: _date(map['updated_at']),
      workTitle: map['work_title'] as String?,
      chapterTitle: map['chapter_title'] as String?,
    );
  }
}

class ReaderStore {
  ReaderStore(Database db)
      : _db = db,
        _app = null;

  ReaderStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  // --------------------------------------------------------------- position

  Future<ReadingPosition?> position(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'reading_positions',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    return rows.isEmpty ? null : ReadingPosition.fromMap(rows.first);
  }

  Future<void> savePosition(ReadingPosition position) async {
    await _database.insert(
      'reading_positions',
      position.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> positionsCount() async {
    final List<Map<String, Object?>> rows =
        await _database.rawQuery('SELECT COUNT(*) AS n FROM reading_positions');
    return (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
  }

  // ------------------------------------------------------------------- marks

  Future<List<ReaderMark>> marksOf(int workId, {MarkKind? kind}) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'reader_marks',
      where: kind == null ? 'work_id = ?' : 'work_id = ? AND kind = ?',
      whereArgs: <Object?>[workId, if (kind != null) kind.name],
      orderBy: 'chapter_index, COALESCE(paragraph_index, 0), id',
    );
    return rows.map(ReaderMark.fromMap).toList();
  }

  Future<List<ReaderMark>> highlightsIn(int workId, int chapterIndex) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'reader_marks',
      where: 'work_id = ? AND kind = ? AND chapter_index = ?',
      whereArgs: <Object?>[workId, MarkKind.highlight.name, chapterIndex],
    );
    return rows.map(ReaderMark.fromMap).toList();
  }

  Future<int> addMark(ReaderMark mark) async {
    return _database.insert('reader_marks', mark.toMap());
  }

  Future<void> updateMarkNote(int id, String? note) async {
    await _database.update(
      'reader_marks',
      <String, Object?>{
        'note': note,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> deleteMark(int id) async {
    await _database
        .delete('reader_marks', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Every quote, newest first, with its story and chapter title.
  Future<List<ReaderMark>> quotes({String? search, int limit = 500}) async {
    final String? needle = search?.trim().toLowerCase();
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT m.*, w.title AS work_title FROM reader_marks m '
      'JOIN works w ON w.id = m.work_id '
      "WHERE m.kind = 'highlight' AND IFNULL(m.note, '') != '' "
      '${needle == null || needle.isEmpty ? '' : "AND (LOWER(m.text) LIKE ? OR LOWER(m.note) LIKE ? OR LOWER(w.title) LIKE ?)"} '
      'ORDER BY m.updated_at DESC LIMIT ?',
      <Object?>[
        if (needle != null && needle.isNotEmpty) ...[
          '%$needle%',
          '%$needle%',
          '%$needle%',
        ],
        limit,
      ],
    );
    return rows.map(ReaderMark.fromMap).toList();
  }

  /// How many highlights and bookmarks a story has, for the work screen.
  Future<int> markCount(int workId) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COUNT(*) AS n FROM reader_marks WHERE work_id = ?',
      <Object?>[workId],
    );
    return (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
  }
}
