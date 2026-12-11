/// Private notes about authors, so I can remember who wrote what and how.
///
/// These notes stay on this device. They are not AO3 notes, they are never
/// sent anywhere, and a sync file carries them like the rest of the library.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// One author and my note about them.
class AuthorNote {
  const AuthorNote({
    required this.authorId,
    required this.authorName,
    required this.note,
    this.updatedAt,
  });

  final int authorId;
  final String authorName;
  final String note;
  final DateTime? updatedAt;

  AuthorNote copyWith({String? note, DateTime? updatedAt}) {
    return AuthorNote(
      authorId: authorId,
      authorName: authorName,
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// An author in the library, with or without a note.
class AuthorChoice {
  const AuthorChoice(
      {required this.id, required this.name, this.workCount = 0});

  final int id;
  final String name;
  final int workCount;
}

class AuthorNoteStore {
  AuthorNoteStore.fromAppDatabase(AppDatabase app) : _app = app;

  final AppDatabase _app;

  /// Every note, with the author's name, newest first.
  Future<List<AuthorNote>> all() async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT a.id AS id, a.name AS name, n.note AS note, '
      'n.updated_at AS updated_at FROM author_notes n '
      'JOIN authors a ON a.id = n.author_id '
      'ORDER BY n.updated_at DESC',
    );
    return <AuthorNote>[
      for (final Map<String, Object?> row in rows)
        AuthorNote(
          authorId: (row['id'] as int?) ?? 0,
          authorName: (row['name'] as String?) ?? 'Unknown author',
          note: (row['note'] as String?) ?? '',
          updatedAt: _date(row['updated_at']),
        ),
    ];
  }

  Future<String?> read(int authorId) async {
    final List<Map<String, Object?>> rows = await _app.db.query(
      'author_notes',
      columns: <String>['note'],
      where: 'author_id = ?',
      whereArgs: <Object?>[authorId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return (rows.first['note'] as String?) ?? '';
  }

  /// Saves a note. An empty note removes it, so nothing empty stays behind.
  Future<void> save(int authorId, String note) async {
    final String text = note.trim();
    if (text.isEmpty) {
      await remove(authorId);
      return;
    }
    await _app.db.insert(
      'author_notes',
      <String, Object?>{
        'author_id': authorId,
        'note': text,
        'updated_at': DateTime.now().toUtc().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(int authorId) async {
    await _app.db.delete(
      'author_notes',
      where: 'author_id = ?',
      whereArgs: <Object?>[authorId],
    );
  }

  /// The authors in my library, most works first, for the "add a note" list.
  Future<List<AuthorChoice>> authors({int limit = 500}) async {
    final List<Map<String, Object?>> rows = await _app.db.rawQuery(
      'SELECT a.id AS id, a.name AS name, COUNT(wa.work_id) AS works '
      'FROM authors a LEFT JOIN work_authors wa ON wa.author_id = a.id '
      'GROUP BY a.id ORDER BY works DESC, a.name COLLATE NOCASE LIMIT ?',
      <Object?>[limit],
    );
    return <AuthorChoice>[
      for (final Map<String, Object?> row in rows)
        AuthorChoice(
          id: (row['id'] as int?) ?? 0,
          name: (row['name'] as String?) ?? 'Unknown author',
          workCount: ((row['works'] as num?) ?? 0).toInt(),
        ),
    ];
  }

  static DateTime? _date(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return null;
  }
}
