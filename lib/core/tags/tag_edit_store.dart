/// Remembers the bookmark tag changes I planned, the ones that failed and the
/// history of every change AO3 accepted.
///
/// Two rules live here:
/// - a planned change is only a note in the library until I press "Save to
///   AO3"; nothing in this file talks to AO3;
/// - a failed or offline change stays as "Pending" until I look at it again.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

/// Where one planned change is.
enum TagEditState {
  pending('pending', 'Pending'),
  sending('sending', 'Sending'),
  sent('sent', 'Saved'),
  failed('failed', 'Failed');

  const TagEditState(this.dbValue, this.label);

  final String dbValue;
  final String label;

  static TagEditState fromDb(Object? value) {
    final String text = value is String ? value : '';
    for (final TagEditState state in TagEditState.values) {
      if (state.dbValue == text) {
        return state;
      }
    }
    return TagEditState.pending;
  }
}

/// The tag names in one stored row: one name per line.
List<String> decodeTags(String value) {
  final List<String> tags = <String>[];
  final Set<String> seen = <String>{};
  for (final String part in value.split('\n')) {
    final String name = part.trim();
    if (name.isEmpty) {
      continue;
    }
    if (seen.add(name.toLowerCase())) {
      tags.add(name);
    }
  }
  return tags;
}

/// The stored form of a tag list.
String encodeTags(List<String> tags) {
  final List<String> clean = <String>[];
  final Set<String> seen = <String>{};
  for (final String tag in tags) {
    final String name = tag.trim();
    if (name.isEmpty) {
      continue;
    }
    if (seen.add(name.toLowerCase())) {
      clean.add(name);
    }
  }
  return clean.join('\n');
}

/// One change I planned but have not sent yet.
class PlannedTagEdit {
  const PlannedTagEdit({
    required this.id,
    required this.bookmarkId,
    required this.workTitle,
    required this.before,
    required this.after,
    required this.state,
    required this.createdAt,
    required this.updatedAt,
    this.workId,
    this.error,
  });

  final int id;
  final String bookmarkId;
  final int? workId;
  final String workTitle;
  final List<String> before;
  final List<String> after;
  final TagEditState state;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? error;

  String get beforeLine => before.join(', ');
  String get afterLine => after.join(', ');
}

/// One change AO3 accepted.
class TagHistoryEntry {
  const TagHistoryEntry({
    required this.id,
    required this.bookmarkId,
    required this.workTitle,
    required this.before,
    required this.after,
    required this.savedAt,
    required this.undone,
  });

  final int id;
  final String bookmarkId;
  final String workTitle;
  final List<String> before;
  final List<String> after;
  final DateTime savedAt;
  final bool undone;
}

class TagEditStore {
  TagEditStore(Database db)
      : _db = db,
        _app = null;

  /// Reads the handle from [AppDatabase] on every call, so the store keeps
  /// working after a backup restore reopens the library.
  TagEditStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  /// Notes one change. A second plan for the same bookmark replaces the first,
  /// so planning twice leaves one row, not two.
  Future<int> plan({
    required String bookmarkId,
    required String workTitle,
    required List<String> before,
    required List<String> after,
    int? workId,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _database.delete(
      'bookmark_tag_edits',
      where: 'bookmark_id = ? AND state IN (?, ?)',
      whereArgs: <Object?>[
        bookmarkId,
        TagEditState.pending.dbValue,
        TagEditState.failed.dbValue,
      ],
    );
    return _database.insert('bookmark_tag_edits', <String, Object?>{
      'bookmark_id': bookmarkId,
      'work_id': workId,
      'work_title': workTitle,
      'before_tags': encodeTags(before),
      'after_tags': encodeTags(after),
      'state': TagEditState.pending.dbValue,
      'created_at': now,
      'updated_at': now,
    });
  }

  /// Changes that still need me: pending, failed, or stuck in "sending" when
  /// the app was closed halfway.
  Future<List<PlannedTagEdit>> waiting() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'bookmark_tag_edits',
      where: 'state IN (?, ?, ?)',
      whereArgs: <Object?>[
        TagEditState.pending.dbValue,
        TagEditState.failed.dbValue,
        TagEditState.sending.dbValue,
      ],
      orderBy: 'updated_at DESC',
    );
    return rows.map(_row).toList();
  }

  Future<List<PlannedTagEdit>> pending() async {
    return (await waiting())
        .where((PlannedTagEdit edit) => edit.state != TagEditState.failed)
        .toList();
  }

  Future<List<PlannedTagEdit>> failed() async {
    return (await waiting())
        .where((PlannedTagEdit edit) => edit.state == TagEditState.failed)
        .toList();
  }

  Future<PlannedTagEdit?> find(int id) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'bookmark_tag_edits',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : _row(rows.first);
  }

  Future<void> markSending(int id) async {
    await _setState(id, TagEditState.sending);
  }

  /// AO3 accepted the change: it leaves the waiting list and joins the history,
  /// so I can undo it later.
  Future<void> markSent(int id) async {
    final PlannedTagEdit? edit = await find(id);
    if (edit == null) {
      return;
    }
    await _database.transaction<void>((Transaction txn) async {
      await txn.insert('bookmark_tag_history', <String, Object?>{
        'bookmark_id': edit.bookmarkId,
        'work_title': edit.workTitle,
        'before_tags': encodeTags(edit.before),
        'after_tags': encodeTags(edit.after),
        'saved_at': DateTime.now().millisecondsSinceEpoch,
        'undone': 0,
      });
      await txn.delete(
        'bookmark_tag_edits',
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
    });
  }

  Future<void> markFailed(int id, String error) async {
    await _database.update(
      'bookmark_tag_edits',
      <String, Object?>{
        'state': TagEditState.failed.dbValue,
        'error': error,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Drops a planned change. This removes a note I wrote, not a bookmark.
  Future<void> forget(int id) async {
    await _database.delete(
      'bookmark_tag_edits',
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<List<TagHistoryEntry>> history({int limit = 30}) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'bookmark_tag_history',
      orderBy: 'saved_at DESC',
      limit: limit,
    );
    return rows
        .map((Map<String, Object?> row) => TagHistoryEntry(
              id: row['id']! as int,
              bookmarkId: (row['bookmark_id'] as String?) ?? '',
              workTitle: (row['work_title'] as String?) ?? '',
              before: decodeTags((row['before_tags'] as String?) ?? ''),
              after: decodeTags((row['after_tags'] as String?) ?? ''),
              savedAt: DateTime.fromMillisecondsSinceEpoch(
                (row['saved_at'] as int?) ?? 0,
              ),
              undone: (row['undone'] as int? ?? 0) == 1,
            ))
        .toList();
  }

  /// Puts the earlier tags back as a new planned change. Nothing is sent until
  /// I press "Save to AO3" for it, so an undo is always mine to confirm.
  Future<int> undo(TagHistoryEntry entry) async {
    final int id = await plan(
      bookmarkId: entry.bookmarkId,
      workTitle: entry.workTitle,
      before: entry.after,
      after: entry.before,
    );
    await _database.update(
      'bookmark_tag_history',
      <String, Object?>{'undone': 1},
      where: 'id = ?',
      whereArgs: <Object?>[entry.id],
    );
    return id;
  }

  Future<void> _setState(int id, TagEditState state) async {
    await _database.update(
      'bookmark_tag_edits',
      <String, Object?>{
        'state': state.dbValue,
        'error': null,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  PlannedTagEdit _row(Map<String, Object?> row) {
    return PlannedTagEdit(
      id: row['id']! as int,
      bookmarkId: (row['bookmark_id'] as String?) ?? '',
      workId: row['work_id'] as int?,
      workTitle: (row['work_title'] as String?) ?? '',
      before: decodeTags((row['before_tags'] as String?) ?? ''),
      after: decodeTags((row['after_tags'] as String?) ?? ''),
      state: TagEditState.fromDb(row['state']),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (row['created_at'] as int?) ?? 0,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['updated_at'] as int?) ?? 0,
      ),
      error: row['error'] as String?,
    );
  }
}
