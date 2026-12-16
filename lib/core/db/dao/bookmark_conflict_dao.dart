/// Saves and reads bookmark tag and bookmark note conflicts.
library;

import 'package:sqflite/sqflite.dart';

import '../../models/bookmark_conflict.dart';
import '../app_database.dart';

class BookmarkConflictDao {
  BookmarkConflictDao(this._database);

  final AppDatabase _database;

  Future<List<BookmarkConflict>> list() async {
    final List<Map<String, Object?>> rows = await _database.db.query(
      'bookmark_conflicts',
      orderBy: 'created_at DESC',
    );
    return <BookmarkConflict>[
      for (final Map<String, Object?> row in rows)
        BookmarkConflict(
          workId: row['work_id']! as int,
          field: (row['field'] as String?) ?? '',
          mine: row['mine'] as String?,
          theirs: row['theirs'] as String?,
          createdAt: row['created_at'] is int
              ? DateTime.fromMillisecondsSinceEpoch(
                  row['created_at']! as int,
                  isUtc: true,
                ).toLocal()
              : null,
        ),
    ];
  }

  Future<int> count() async {
    final List<Map<String, Object?>> rows = await _database.db
        .rawQuery('SELECT COUNT(*) AS n FROM bookmark_conflicts');
    final Object? value = rows.isEmpty ? null : rows.first['n'];
    return value is int ? value : 0;
  }

  /// Saves one conflict, replacing an older one for the same work and field.
  Future<void> save(BookmarkConflict conflict) async {
    await _database.db.insert(
      'bookmark_conflicts',
      <String, Object?>{
        'work_id': conflict.workId,
        'field': conflict.field,
        'mine': conflict.mine,
        'theirs': conflict.theirs,
        'created_at': (conflict.createdAt ?? DateTime.now())
            .toUtc()
            .millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> remove(int workId, String field) async {
    await _database.db.delete(
      'bookmark_conflicts',
      where: 'work_id = ? AND field = ?',
      whereArgs: <Object?>[workId, field],
    );
  }

  Future<void> removeForWork(int workId) async {
    await _database.db.delete(
      'bookmark_conflicts',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }
}
