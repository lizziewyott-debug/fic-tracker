/// My reread history: when I read a story again, how I rated it and what I
/// thought. One row per reread; the first read is kept by the work itself.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// One time I read a work again.
class Reread {
  const Reread({
    this.id,
    required this.workId,
    this.workTitle = '',
    this.startedAt,
    this.finishedAt,
    this.rating,
    this.thoughts,
    this.createdAt,
  });

  final int? id;
  final int workId;

  /// The work's title, filled in when the row is read back.
  final String workTitle;

  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// My rating for this reread, 1 to 5 stars.
  final int? rating;

  final String? thoughts;
  final DateTime? createdAt;

  bool get isFinished => finishedAt != null;

  Reread copyWith({
    int? id,
    int? workId,
    String? workTitle,
    DateTime? startedAt,
    DateTime? finishedAt,
    int? rating,
    String? thoughts,
    DateTime? createdAt,
  }) {
    return Reread(
      id: id ?? this.id,
      workId: workId ?? this.workId,
      workTitle: workTitle ?? this.workTitle,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      rating: rating ?? this.rating,
      thoughts: thoughts ?? this.thoughts,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class RereadStore {
  RereadStore(Database db)
      : _db = db,
        _app = null;

  /// Reads the handle from [AppDatabase] on every call, so the store keeps
  /// working after a backup restore reopens the library.
  RereadStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  Future<int> add(Reread reread) {
    return _database.insert('rereads', <String, Object?>{
      'work_id': reread.workId,
      'started_at': reread.startedAt?.millisecondsSinceEpoch,
      'finished_at': reread.finishedAt?.millisecondsSinceEpoch,
      'personal_rating': reread.rating,
      'thoughts': reread.thoughts,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> update(Reread reread) async {
    final int? id = reread.id;
    if (id == null) {
      await add(reread);
      return;
    }
    await _database.update(
      'rereads',
      <String, Object?>{
        'started_at': reread.startedAt?.millisecondsSinceEpoch,
        'finished_at': reread.finishedAt?.millisecondsSinceEpoch,
        'personal_rating': reread.rating,
        'thoughts': reread.thoughts,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Removes my note about a reread. It does not touch the work or its
  /// bookmark.
  Future<void> remove(int id) async {
    await _database
        .delete('rereads', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<List<Reread>> forWork(int workId) async {
    return _read(where: 'r.work_id = ?', args: <Object?>[workId]);
  }

  /// Every reread, newest finish first.
  Future<List<Reread>> all() => _read();

  Future<List<Reread>> inYear(int year) async {
    return _read(
      where: 'r.finished_at BETWEEN ? AND ?',
      args: <Object?>[
        DateTime(year, 1, 1).millisecondsSinceEpoch,
        DateTime(year + 1, 1, 1).millisecondsSinceEpoch,
      ],
    );
  }

  Future<List<Reread>> _read({
    String? where,
    List<Object?> args = const <Object?>[],
  }) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT r.*, w.title AS work_title FROM rereads r '
      'LEFT JOIN works w ON w.id = r.work_id '
      '${where == null ? '' : 'WHERE $where'} '
      'ORDER BY COALESCE(r.finished_at, r.started_at, r.created_at) DESC',
      args,
    );
    return rows.map(_row).toList();
  }

  static int? _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static DateTime? _date(Object? value) {
    final int? ms = _int(value);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Reread _row(Map<String, Object?> row) {
    return Reread(
      id: _int(row['id']),
      workId: _int(row['work_id']) ?? 0,
      workTitle: (row['work_title'] as String?) ?? 'Removed work',
      startedAt: _date(row['started_at']),
      finishedAt: _date(row['finished_at']),
      rating: _int(row['personal_rating']),
      thoughts: row['thoughts'] as String?,
      createdAt: _date(row['created_at']),
    );
  }
}
