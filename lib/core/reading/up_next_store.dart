/// The short \"Up next\" queue: what I plan to read next, in my order.
///
/// It is separate from To Be Read. To Be Read is the whole shelf of what waits;
/// Up next is the few fics I mean to open soon. It holds fic ids only, so it
/// stays small and never duplicates a fic.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// One place in the queue.
class UpNextEntry {
  const UpNextEntry({
    required this.workId,
    required this.position,
    required this.addedAt,
  });

  final int workId;
  final int position;
  final DateTime addedAt;
}

class UpNextStore {
  UpNextStore(Database db)
      : _db = db,
        _app = null;

  UpNextStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// The queue, in order.
  Future<List<UpNextEntry>> entries() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'up_next',
      orderBy: 'position, added_at',
    );
    return <UpNextEntry>[
      for (final Map<String, Object?> row in rows)
        UpNextEntry(
          workId: (row['work_id'] as num?)?.toInt() ?? 0,
          position: (row['position'] as num?)?.toInt() ?? 0,
          addedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['added_at'] as num?)?.toInt() ?? 0,
          ),
        ),
    ];
  }

  Future<int> count() async {
    final List<Map<String, Object?>> rows =
        await _database.rawQuery('SELECT COUNT(*) AS n FROM up_next');
    return (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
  }

  Future<bool> contains(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'up_next',
      columns: <String>['work_id'],
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Adds a fic at the end. Adding the same fic twice changes nothing.
  Future<bool> add(int workId) async {
    if (await contains(workId)) {
      return false;
    }
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COALESCE(MAX(position), -1) + 1 AS next FROM up_next',
    );
    final int position = (rows.first['next'] as num?)?.toInt() ?? 0;
    await _database.insert('up_next', <String, Object?>{
      'work_id': workId,
      'position': position,
      'added_at': DateTime.now().millisecondsSinceEpoch,
    });
    return true;
  }

  Future<void> remove(int workId) async {
    await _database
        .delete('up_next', where: 'work_id = ?', whereArgs: <Object?>[workId]);
  }

  Future<void> clear() => _database.delete('up_next');

  /// Moves one fic to [toIndex] and renumbers the queue from zero.
  Future<void> move(int workId, int toIndex) async {
    final List<UpNextEntry> all = await entries();
    final int from = all.indexWhere((UpNextEntry e) => e.workId == workId);
    if (from < 0) {
      return;
    }
    final UpNextEntry item = all.removeAt(from);
    final int target = toIndex.clamp(0, all.length);
    all.insert(target, item);
    await _writeOrder(all);
  }

  Future<void> _writeOrder(List<UpNextEntry> ordered) async {
    await _database.transaction<void>((Transaction txn) async {
      for (int i = 0; i < ordered.length; i++) {
        await txn.update(
          'up_next',
          <String, Object?>{'position': i},
          where: 'work_id = ?',
          whereArgs: <Object?>[ordered[i].workId],
        );
      }
    });
  }
}
