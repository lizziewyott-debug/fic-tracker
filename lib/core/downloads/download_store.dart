/// Reading and writing the download tables.
///
/// Two promises are kept here:
/// - an older copy is never overwritten or removed by the app, so a new file
///   only ever adds a row and moves the "current" mark;
/// - a queue keeps its place in the database, so closing the app does not lose
///   it.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/enums.dart';
import 'download_models.dart';

/// One fingerprint of a chapter, kept to spot an edit or a removal later.
class ChapterSnapshot {
  const ChapterSnapshot({
    required this.workId,
    required this.chapterIndex,
    required this.fingerprint,
    this.title,
    this.words = 0,
    this.seenAt,
  });

  final int workId;
  final int chapterIndex;
  final String fingerprint;
  final String? title;
  final int words;
  final DateTime? seenAt;
}

class DownloadStore {
  DownloadStore(Database db)
      : _db = db,
        _app = null;

  DownloadStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  // ----------------------------------------------------------------- records

  Future<int> addRecord(DownloadRecord record) {
    return _database.insert('downloads', record.toMap());
  }

  /// Marks every older copy as not current, then saves the new one as current.
  Future<int> addNewest(DownloadRecord record) async {
    await _database.update(
      'downloads',
      <String, Object?>{'is_current': 0},
      where: 'work_id = ? AND is_current = 1',
      whereArgs: <Object?>[record.workId],
    );
    return addRecord(record);
  }

  Future<List<DownloadRecord>> recordsFor(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'downloads',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      orderBy: 'downloaded_at DESC, id DESC',
    );
    return rows.map(DownloadRecord.fromMap).toList();
  }

  Future<DownloadRecord?> currentFor(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'downloads',
      where: 'work_id = ? AND is_current = 1',
      whereArgs: <Object?>[workId],
      orderBy: 'downloaded_at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : DownloadRecord.fromMap(rows.first);
  }

  Future<List<DownloadRecord>> currentRecords() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'downloads',
      where: 'is_current = 1',
      orderBy: 'downloaded_at DESC',
    );
    return rows.map(DownloadRecord.fromMap).toList();
  }

  Future<List<DownloadRecord>> allRecords() async {
    final List<Map<String, Object?>> rows =
        await _database.query('downloads', orderBy: 'downloaded_at DESC');
    return rows.map(DownloadRecord.fromMap).toList();
  }

  Future<List<DownloadRecord>> recordsWithPaths() async {
    final List<Map<String, Object?>> rows = await _database.query('downloads',
        orderBy: 'work_id, downloaded_at DESC');
    return rows.map(DownloadRecord.fromMap).toList();
  }

  /// Removes one row. The caller deletes the file first, after I confirm.
  Future<void> deleteRecord(int id) async {
    await _database
        .delete('downloads', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Makes the newest remaining copy current, or clears the mark.
  Future<void> refreshCurrent(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'downloads',
      columns: <String>['id'],
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      orderBy: 'downloaded_at DESC, id DESC',
      limit: 1,
    );
    await _database.update(
      'downloads',
      <String, Object?>{'is_current': 0},
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
    if (rows.isNotEmpty) {
      await _database.update(
        'downloads',
        <String, Object?>{'is_current': 1},
        where: 'id = ?',
        whereArgs: <Object?>[rows.first['id']],
      );
    }
  }

  // -------------------------------------------------------------------- jobs

  Future<int> createJob({
    required DownloadSource kind,
    required List<DownloadFormat> formats,
    String? folder,
    required List<int> workIds,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final String formatList =
        formats.map((DownloadFormat f) => f.name).join(',');
    return _database.transaction<int>((Transaction txn) async {
      final int jobId = await txn.insert('download_jobs', <String, Object?>{
        'kind': kind.name,
        'state': DownloadJobState.queued.name,
        'created_at': now,
        'folder': folder,
        'formats': formatList,
        'total': workIds.length * formats.length,
      });
      final Batch batch = txn.batch();
      for (final int workId in workIds) {
        for (final DownloadFormat format in formats) {
          batch.insert('download_items', <String, Object?>{
            'job_id': jobId,
            'work_id': workId,
            'format': format.name,
            'state': DownloadItemState.queued.name,
            'updated_at': now,
          });
        }
      }
      await batch.commit(noResult: true);
      return jobId;
    });
  }

  Future<DownloadJob?> job(int id) async {
    final List<Map<String, Object?>> rows = await _database.query(
        'download_jobs',
        where: 'id = ?',
        whereArgs: <Object?>[id],
        limit: 1);
    return rows.isEmpty ? null : DownloadJob.fromMap(rows.first);
  }

  Future<DownloadJob?> latestJob() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'download_jobs',
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : DownloadJob.fromMap(rows.first);
  }

  /// The newest job that is still open: waiting, running or paused.
  Future<DownloadJob?> openJob() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'download_jobs',
      where: 'state IN (?, ?, ?)',
      whereArgs: <Object?>[
        DownloadJobState.queued.name,
        DownloadJobState.running.name,
        DownloadJobState.paused.name,
      ],
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : DownloadJob.fromMap(rows.first);
  }

  Future<void> setJobState(
    int jobId,
    DownloadJobState state, {
    String? error,
    bool stampStart = false,
    bool stampFinish = false,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _database.update(
      'download_jobs',
      <String, Object?>{
        'state': state.name,
        if (stampStart) 'started_at': now,
        if (stampFinish) 'finished_at': now,
        if (error != null) 'error': error,
      },
      where: 'id = ?',
      whereArgs: <Object?>[jobId],
    );
  }

  /// Recomputes the job counters from its items, so they never drift.
  Future<DownloadJob?> refreshJobCounts(int jobId) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT state, COUNT(*) AS n FROM download_items WHERE job_id = ? GROUP BY state',
      <Object?>[jobId],
    );
    int done = 0;
    int failed = 0;
    int skipped = 0;
    int total = 0;
    for (final Map<String, Object?> row in rows) {
      final int count = (row['n'] as num?)?.toInt() ?? 0;
      total += count;
      switch (DownloadItemState.fromDb(row['state'])) {
        case DownloadItemState.done:
          done = count;
        case DownloadItemState.failed:
          failed = count;
        case DownloadItemState.skipped:
          skipped = count;
        case DownloadItemState.queued:
          break;
      }
    }
    await _database.update(
      'download_jobs',
      <String, Object?>{
        'done': done,
        'failed': failed,
        'skipped': skipped,
        'total': total,
      },
      where: 'id = ?',
      whereArgs: <Object?>[jobId],
    );
    return job(jobId);
  }

  // ------------------------------------------------------------------- items

  Future<List<DownloadJobItem>> itemsOf(int jobId,
      {DownloadItemState? state}) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'download_items',
      where: state == null ? 'job_id = ?' : 'job_id = ? AND state = ?',
      whereArgs: <Object?>[jobId, if (state != null) state.name],
      orderBy: 'id',
    );
    return rows.map(DownloadJobItem.fromMap).toList();
  }

  Future<List<DownloadJobItem>> queuedItems(int jobId,
      {int limit = 500}) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'download_items',
      where: 'job_id = ? AND state = ?',
      whereArgs: <Object?>[jobId, DownloadItemState.queued.name],
      orderBy: 'id',
      limit: limit,
    );
    return rows.map(DownloadJobItem.fromMap).toList();
  }

  Future<void> setItemState(
    int itemId,
    DownloadItemState state, {
    String? filePath,
    String? error,
  }) async {
    await _database.update(
      'download_items',
      <String, Object?>{
        'state': state.name,
        'file_path': filePath,
        'error': error,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[itemId],
    );
  }

  /// Puts failed items back in the queue, for "Retry Failed".
  Future<int> requeueFailed(int jobId) async {
    final int changed = await _database.update(
      'download_items',
      <String, Object?>{
        'state': DownloadItemState.queued.name,
        'error': null,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'job_id = ? AND state = ?',
      whereArgs: <Object?>[jobId, DownloadItemState.failed.name],
    );
    await refreshJobCounts(jobId);
    return changed;
  }

  /// Marks anything left "queued" on a closed job as skipped, so a stale job
  /// never restarts on its own.
  Future<void> closeLeftovers(int jobId) async {
    await _database.update(
      'download_items',
      <String, Object?>{
        'state': DownloadItemState.skipped.name,
        'error': 'Stopped before this file was asked for',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'job_id = ? AND state = ?',
      whereArgs: <Object?>[jobId, DownloadItemState.queued.name],
    );
    await refreshJobCounts(jobId);
  }

  // -------------------------------------------------------------- chapters

  Future<Map<int, ChapterSnapshot>> snapshotsOf(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'chapter_snapshots',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
    return <int, ChapterSnapshot>{
      for (final Map<String, Object?> row in rows)
        (row['chapter_index'] as num?)?.toInt() ?? 0: ChapterSnapshot(
          workId: workId,
          chapterIndex: (row['chapter_index'] as num?)?.toInt() ?? 0,
          fingerprint: (row['fingerprint'] as String?) ?? '',
          title: row['title'] as String?,
          words: (row['words'] as num?)?.toInt() ?? 0,
        ),
    };
  }

  Future<void> saveSnapshot(ChapterSnapshot snapshot) async {
    await _database.insert(
      'chapter_snapshots',
      <String, Object?>{
        'work_id': snapshot.workId,
        'chapter_index': snapshot.chapterIndex,
        'title': snapshot.title,
        'words': snapshot.words,
        'fingerprint': snapshot.fingerprint,
        'seen_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSnapshot(int workId, int chapterIndex) async {
    await _database.delete(
      'chapter_snapshots',
      where: 'work_id = ? AND chapter_index = ?',
      whereArgs: <Object?>[workId, chapterIndex],
    );
  }

  Future<int> snapshotCount(int workId) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COUNT(*) AS n FROM chapter_snapshots WHERE work_id = ?',
      <Object?>[workId],
    );
    return (rows.isEmpty ? 0 : (rows.first['n'] as num?)?.toInt()) ?? 0;
  }
}
