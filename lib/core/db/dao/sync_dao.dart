/// Database reads and writes for sync: the log, notices and followed authors.
///
/// There is no delete of a work here. A work AO3 removed keeps its row and is
/// only flagged, as MASTER_PROMPT.md requires.
library;

import 'package:sqflite/sqflite.dart';

import '../../sync/sync_models.dart';
import '../app_database.dart';

/// An author I follow.
class FollowedAuthor {
  const FollowedAuthor({
    required this.id,
    required this.name,
    this.ao3Url,
    this.lastCheckedAt,
  });

  final int id;
  final String name;
  final String? ao3Url;
  final DateTime? lastCheckedAt;
}

/// The smallest facts the sync needs about a work.
class WorkRef {
  const WorkRef({required this.id, required this.ao3Id, this.chaptersPosted});

  final int id;
  final String ao3Id;
  final int? chaptersPosted;
}

class SyncDao {
  SyncDao(this._app);

  final AppDatabase _app;

  Database get _db => _app.db;

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  // ------------------------------------------------------------------- runs

  Future<int> startRun(SyncKind kind) {
    return _db.insert('sync_runs', <String, Object?>{
      'kind': kind.name,
      'started_at': _now(),
      'state': 'running',
    });
  }

  Future<void> finishRun(
    int id, {
    required String state,
    int pagesRead = 0,
    int worksSeen = 0,
    int worksNew = 0,
    int worksChanged = 0,
    int worksFlagged = 0,
    int worksSkipped = 0,
    int noticesMade = 0,
    String? error,
  }) {
    return _db.update(
      'sync_runs',
      <String, Object?>{
        'finished_at': _now(),
        'pages_read': pagesRead,
        'works_seen': worksSeen,
        'works_new': worksNew,
        'works_changed': worksChanged,
        'works_flagged': worksFlagged,
        'works_skipped': worksSkipped,
        'notices_made': noticesMade,
        'state': state,
        'error': error,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<SyncRunRecord?> lastRun() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'sync_runs',
      orderBy: 'started_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : SyncRunRecord.fromMap(rows.first);
  }

  Future<List<SyncRunRecord>> recentRuns({int limit = 20}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'sync_runs',
      orderBy: 'started_at DESC',
      limit: limit,
    );
    return rows.map(SyncRunRecord.fromMap).toList();
  }

  /// When a full check last finished, from a full sync or a first import.
  Future<DateTime?> lastFullCheckAt() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'sync_runs',
      columns: <String>['started_at'],
      where: 'kind IN (?, ?) AND state = ?',
      whereArgs: <Object?>[
        SyncKind.full.name,
        SyncKind.importAll.name,
        'done',
      ],
      orderBy: 'started_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final Object? value = rows.first['started_at'];
    if (value is! int) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(value);
  }

  // ---------------------------------------------------------------- notices

  Future<void> addNotice(Notice notice) async {
    await _db.insert('notices', notice.toMap()..remove('id'));
  }

  /// True when this exact notice is already there, so a second sync does not
  /// add it again.
  Future<bool> noticeExists({
    required NoticeKind kind,
    int? workId,
    String? authorName,
    required String detail,
  }) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'notices',
      columns: <String>['id'],
      where: 'kind = ? AND IFNULL(work_id, -1) = ? AND '
          "IFNULL(author_name, '') = ? AND IFNULL(detail, '') = ?",
      whereArgs: <Object?>[kind.name, workId ?? -1, authorName ?? '', detail],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List<Notice>> notices(
      {bool unreadOnly = false, int limit = 50}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'notices',
      where: unreadOnly ? 'is_read = 0' : null,
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(Notice.fromMap).toList();
  }

  Future<int> unreadNoticeCount() async {
    final List<Map<String, Object?>> rows = await _db
        .rawQuery('SELECT COUNT(*) AS n FROM notices WHERE is_read = 0');
    final Object? value = rows.isEmpty ? null : rows.first['n'];
    return value is int ? value : 0;
  }

  Future<void> markNoticesRead() async {
    await _db.update('notices', <String, Object?>{'is_read': 1},
        where: 'is_read = 0');
  }

  // ------------------------------------------------------------------ works

  /// The library row for a link, used for external bookmarks.
  Future<int?> workIdForUrl(String url) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'works',
      columns: <String>['id'],
      where: 'work_url = ?',
      whereArgs: <Object?>[url],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['id'] as int?;
  }

  /// Works whose own AO3 page should be read next. The least recently read
  /// come first, so a routine sync works through the library over time.
  Future<List<WorkRef>> worksNeedingDetails({
    required int limit,
    bool wipOnly = false,
  }) async {
    final String wipClause = wipOnly
        ? 'AND (chapters_total IS NULL OR chapters_total = 0 '
            'OR chapters_posted < chapters_total) '
        : '';
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT id, ao3_id, chapters_posted FROM works '
      'WHERE ao3_id IS NOT NULL AND is_external = 0 $wipClause'
      'ORDER BY IFNULL(ao3_fetched_at, 0) ASC LIMIT ?',
      <Object?>[limit],
    );
    return rows
        .map((Map<String, Object?> row) => WorkRef(
              id: row['id']! as int,
              ao3Id: (row['ao3_id'] as String?) ?? '',
              chaptersPosted: row['chapters_posted'] as int?,
            ))
        .where((WorkRef ref) => ref.ao3Id.isNotEmpty)
        .toList();
  }

  /// Ids of the works I already have from one author, for "new work" notices.
  Future<Set<String>> ao3IdsOfAuthor(int authorId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT w.ao3_id AS ao3_id FROM works w '
      'JOIN work_authors wa ON wa.work_id = w.id '
      'WHERE wa.author_id = ? AND w.ao3_id IS NOT NULL',
      <Object?>[authorId],
    );
    return <String>{
      for (final Map<String, Object?> row in rows)
        if (row['ao3_id'] is String) row['ao3_id']! as String,
    };
  }

  // ---------------------------------------------------------------- authors

  Future<List<FollowedAuthor>> followedAuthors({int limit = 10}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'authors',
      columns: <String>['id', 'name', 'ao3_url', 'last_checked_at'],
      where: 'is_followed = 1',
      orderBy: 'IFNULL(last_checked_at, 0) ASC',
      limit: limit,
    );
    return rows.map((Map<String, Object?> row) {
      final Object? checked = row['last_checked_at'];
      return FollowedAuthor(
        id: row['id']! as int,
        name: (row['name'] as String?) ?? '',
        ao3Url: row['ao3_url'] as String?,
        lastCheckedAt: checked is int
            ? DateTime.fromMillisecondsSinceEpoch(checked, isUtc: true)
                .toLocal()
            : null,
      );
    }).toList();
  }

  Future<void> setFollowed(int authorId, bool followed) async {
    await _db.update(
      'authors',
      <String, Object?>{'is_followed': followed ? 1 : 0},
      where: 'id = ?',
      whereArgs: <Object?>[authorId],
    );
  }

  Future<void> markAuthorChecked(int authorId) async {
    await _db.update(
      'authors',
      <String, Object?>{'last_checked_at': _now()},
      where: 'id = ?',
      whereArgs: <Object?>[authorId],
    );
  }
}
