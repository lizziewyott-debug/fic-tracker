/// The changes found when a new copy of a downloaded fic arrived.
///
/// Only changed, added and removed chapters are kept, with their old and new
/// text. The story files stay in the downloads folder, both the old and the
/// new, so nothing is lost.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import 'chapter_diff.dart';

class ChapterChangeStore {
  ChapterChangeStore(Database db)
      : _db = db,
        _app = null;

  ChapterChangeStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// Replaces the saved changes of one fic with the newest comparison.
  Future<void> replace(int workId, List<ChapterChange> changes) async {
    await _database.transaction<void>((Transaction txn) async {
      await txn.delete('chapter_changes',
          where: 'work_id = ?', whereArgs: <Object?>[workId]);
      for (final ChapterChange change in changes) {
        await txn.insert('chapter_changes', <String, Object?>{
          'work_id': workId,
          'chapter_index': change.index,
          'kind': change.kind.name,
          'old_title': change.oldTitle,
          'new_title': change.newTitle,
          'old_text': change.oldText,
          'new_text': change.newText,
          'seen_at': DateTime.now().millisecondsSinceEpoch,
        });
      }
    });
  }

  Future<List<ChapterChange>> changesOf(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'chapter_changes',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      orderBy: 'chapter_index, id',
    );
    return <ChapterChange>[
      for (final Map<String, Object?> row in rows)
        ChapterChange(
          index: (row['chapter_index'] as num?)?.toInt() ?? 0,
          kind: ChapterChangeKind.values
                  .where((ChapterChangeKind kind) =>
                      kind.name == row['kind']?.toString())
                  .firstOrNull ??
              ChapterChangeKind.changed,
          oldTitle: row['old_title'] as String?,
          newTitle: row['new_title'] as String?,
          oldText: row['old_text'] as String?,
          newText: row['new_text'] as String?,
        ),
    ];
  }

  Future<int> countFor(int workId) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COUNT(*) AS n FROM chapter_changes WHERE work_id = ?',
      <Object?>[workId],
    );
    return (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
  }

  Future<void> clear(int workId) async {
    await _database.delete('chapter_changes',
        where: 'work_id = ?', whereArgs: <Object?>[workId]);
  }
}
