/// Changes many fics at once, with a report I can act on.
///
/// Every action here:
/// - changes only this device, and only the fields I chose;
/// - skips a fic that already has the value, with a plain reason;
/// - keeps what worked when a fic fails, and names the failure;
/// - gives back an [BulkUndo] that puts the old values back.
///
/// The trash keeps the row. Nothing here deletes a fic, a bookmark or a note.
library;

import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;

import 'package:sqflite/sqflite.dart';

import '../ao3/gone/gone_check.dart';
import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/work_dao.dart';
import '../downloads/download_models.dart';
import '../downloads/download_queue.dart';
import '../downloads/download_service.dart';
import '../maintenance/duplicate_finder.dart';
import '../safety/activity_log.dart';
import '../models/enums.dart';
import '../models/work.dart';
import '../org/org_store.dart';
import '../sync/status_choice_store.dart';
import 'bulk_edit.dart';
import 'last_bulk_undo.dart';
import 'library_columns.dart';
import 'pick_hide.dart';

/// What one batch did.
class BulkRun {
  BulkRun({
    required this.label,
    this.applied = const <int>[],
    this.skipped = const <int, String>{},
    this.failed = const <int, String>{},
    this.undo,
  });

  /// Plain words for the button, such as "set the reading status".
  final String label;

  /// The fics that now have the new value.
  final List<int> applied;

  /// The fics that needed no change, with the reason.
  final Map<int, String> skipped;

  /// The fics that could not be changed, with the reason.
  final Map<int, String> failed;

  final BulkUndo? undo;

  bool get changed => applied.isNotEmpty;
  int get count => applied.length;

  /// One short line for the screen. It says what happened, in plain words.
  String get summary {
    final String done = applied.length == 1
        ? 'Changed 1 fic'
        : 'Changed ${applied.length} fics';
    final String kept = skipped.isEmpty ? '' : ', skipped ${skipped.length}';
    final String broke = failed.isEmpty ? '' : ', failed ${failed.length}';
    return '$done$kept$broke.';
  }

  /// The same run with the failures dropped, so "Retry failed" can add to it.
  BulkRun merge(BulkRun next) => BulkRun(
        label: label,
        applied: <int>[...applied, ...next.applied],
        skipped: <int, String>{...skipped, ...next.skipped},
        failed: next.failed,
        undo: next.undo ?? undo,
      );
}

/// One line of the recent history.
class BulkHistoryEntry {
  const BulkHistoryEntry({
    required this.label,
    required this.count,
    required this.at,
  });

  final String label;
  final int count;
  final DateTime at;

  Map<String, Object?> toJson() => <String, Object?>{
        'label': label,
        'count': count,
        'at': at.toUtc().toIso8601String(),
      };

  static BulkHistoryEntry? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String label = (value['label'] as String?)?.trim() ?? '';
    if (label.isEmpty) {
      return null;
    }
    final DateTime at =
        DateTime.tryParse(value['at']?.toString() ?? '')?.toLocal() ??
            DateTime.now();
    return BulkHistoryEntry(
      label: label,
      count: (value['count'] as num?)?.toInt() ?? 0,
      at: at,
    );
  }
}

/// The last few batches, kept in one settings key so a backup carries them.
class BulkHistory {
  BulkHistory(this._settings);

  static const String key = 'bulk.history';

  /// A short list, so the setting stays small.
  static const int keep = 10;

  final SettingsDao _settings;

  Future<List<BulkHistoryEntry>> recent() async {
    final String? text = await _settings.read(key);
    if (text == null || text.trim().isEmpty) {
      return const <BulkHistoryEntry>[];
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is! List) {
        return const <BulkHistoryEntry>[];
      }
      return <BulkHistoryEntry>[
        for (final Object? item in decoded)
          if (BulkHistoryEntry.fromJson(item) != null)
            BulkHistoryEntry.fromJson(item)!,
      ];
    } on FormatException {
      return const <BulkHistoryEntry>[];
    }
  }

  Future<void> add(BulkHistoryEntry entry) async {
    final List<BulkHistoryEntry> list = <BulkHistoryEntry>[
      entry,
      ...await recent(),
    ];
    await _settings.write(
      key,
      jsonEncode(<Map<String, Object?>>[
        for (final BulkHistoryEntry item in list.take(keep)) item.toJson(),
      ]),
    );
  }

  Future<void> clear() => _settings.remove(key);
}

/// The actions the selection bar offers that change the library itself.
class BulkActions {
  BulkActions({
    required AppDatabase database,
    required WorkDao works,
    required SettingsDao settings,
    required LibraryColumnStore columns,
  })  : _database = database,
        _works = works,
        _settings = settings,
        _columns = columns;

  final AppDatabase _database;
  final WorkDao _works;
  final SettingsDao _settings;
  final LibraryColumnStore _columns;

  Database get _db => _database.db;

  BulkEditor get _editor => BulkEditor(_database, _works, _columns);

  BulkHistory get history => BulkHistory(_settings);

  // ---------------------------------------------------------------- helpers

  static List<int> _ids(List<Work> works) => <int>[
        for (final Work work in works)
          if (work.id != null) work.id!,
      ];

  Future<BulkRun> _finish(BulkRun run, {bool remember = true}) async {
    if (remember && run.changed) {
      LastBulkUndo.remember(run.undo);
      await history.add(BulkHistoryEntry(
        label: run.label,
        count: run.count,
        at: DateTime.now(),
      ));
      try {
        await ActivityLog(rootFolder: p.dirname(_database.filePath)).add(
          kind: ActivityKind.bulk,
          action: 'bulk change: ${run.label}',
          summary: '${run.summary} The selection bar or Home can undo this '
              'until you close the app.',
        );
      } on Object {
        // The batch itself is the important part.
      }
    }
    return run;
  }

  /// Writes one column to every fic that does not have the value.
  Future<BulkRun> _writeColumn(
    String label,
    List<Work> works,
    String column,
    Object? value, {
    required Object? Function(Work work) current,
  }) async {
    final Map<int, String> skipped = <int, String>{};
    final List<int> ids = <int>[];
    for (final Work work in works) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      if (current(work) == value) {
        skipped[id] = 'already has this value';
        continue;
      }
      ids.add(id);
    }
    if (ids.isEmpty) {
      return _finish(
        BulkRun(label: label, skipped: skipped),
        remember: false,
      );
    }
    final Map<int, Object?> before = await _before(ids, column);
    try {
      await _write(ids, column, value);
    } on Object catch (error) {
      return BulkRun(
        label: label,
        skipped: skipped,
        failed: <int, String>{
          for (final int id in ids) id: 'could not be saved: $error',
        },
      );
    }
    return _finish(BulkRun(
      label: label,
      applied: ids,
      skipped: skipped,
      undo: _restore(label, column, before),
    ));
  }

  Future<Map<int, Object?>> _before(List<int> ids, String column) async {
    final Map<int, Object?> values = <int, Object?>{};
    for (int start = 0; start < ids.length; start += 400) {
      final List<int> slice = ids.sublist(
        start,
        (start + 400) > ids.length ? ids.length : start + 400,
      );
      final List<Map<String, Object?>> rows = await _db.query(
        'works',
        columns: <String>['id', column],
        where: 'id IN (${List<String>.filled(slice.length, '?').join(',')})',
        whereArgs: slice,
      );
      for (final Map<String, Object?> row in rows) {
        values[(row['id']! as num).toInt()] = row[column];
      }
    }
    return values;
  }

  Future<void> _write(List<int> ids, String column, Object? value) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        await txn.update(
          'works',
          <String, Object?>{column: value, 'updated_at': now},
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
    });
  }

  BulkUndo _restore(String label, String column, Map<int, Object?> before) {
    return BulkUndo(
      label: 'Undo: $label',
      apply: () async {
        final int now = DateTime.now().millisecondsSinceEpoch;
        await _db.transaction<void>((Transaction txn) async {
          for (final MapEntry<int, Object?> entry in before.entries) {
            await txn.update(
              'works',
              <String, Object?>{column: entry.value, 'updated_at': now},
              where: 'id = ?',
              whereArgs: <Object?>[entry.key],
            );
          }
        });
      },
    );
  }

  static int? _millis(DateTime? date) => date?.toUtc().millisecondsSinceEpoch;

  // ---------------------------------------------------------------- fields

  Future<BulkRun> setReadingStatus(
      List<Work> works, ReadingStatus value) async {
    Set<int> answeredBefore = <int>{};
    try {
      answeredBefore = await StatusChoiceStore(_settings).answered();
    } on Object {
      // The status is still saved; Undo may leave a marker behind.
    }
    final BulkRun run = await _writeColumn(
      'set the reading status to ${value.label}',
      works,
      'reading_status',
      value.dbValue,
      current: (Work work) => work.readingStatus.dbValue,
    );
    if (!run.changed) {
      return run;
    }
    await rememberManualChoice(_settings, run.applied);
    final BulkUndo? undo = run.undo;
    final List<int> added = run.applied
        .where((int id) => !answeredBefore.contains(id))
        .toList(growable: false);
    if (undo == null || added.isEmpty) {
      return run;
    }
    return BulkRun(
      label: run.label,
      applied: run.applied,
      skipped: run.skipped,
      failed: run.failed,
      undo: BulkUndo(
        label: undo.label,
        apply: () async {
          await undo.apply();
          try {
            await StatusChoiceStore(_settings).forget(added);
          } on Object {
            // The status is back. A marker left behind is only a convenience.
          }
        },
      ),
    );
  }

  Future<BulkRun> setFavourite(List<Work> works, bool value) {
    return _writeColumn(
      value ? 'mark as favourite' : 'remove the favourite mark',
      works,
      'is_favorite',
      value ? 1 : 0,
      current: (Work work) => work.isFavorite ? 1 : 0,
    );
  }

  Future<BulkRun> setPriority(List<Work> works, Priority value) {
    return _writeColumn(
      'set the TBR priority to ${value.label}',
      works,
      'tbr_priority',
      value.dbValue,
      current: (Work work) => work.priority.dbValue,
    );
  }

  Future<BulkRun> setRecommendedBy(List<Work> works, String name) {
    final String clean = name.trim();
    return _writeColumn(
      clean.isEmpty ? 'clear who recommended it' : 'set who recommended it',
      works,
      'recommended_by',
      clean.isEmpty ? null : clean,
      current: (Work work) => work.recommendedBy,
    );
  }

  Future<BulkRun> setRating(List<Work> works, int? rating) {
    return _writeColumn(
      rating == null ? 'clear my rating' : 'set $rating stars',
      works,
      'personal_rating',
      rating,
      current: (Work work) => work.personalRating,
    );
  }

  /// Sets the date started, the date finished, or both. A null date is left
  /// as it is, so the two fields can be changed apart.
  Future<BulkRun> setDates(
    List<Work> works, {
    DateTime? started,
    DateTime? finished,
  }) async {
    final Map<int, String> skipped = <int, String>{};
    final Map<int, Object?> beforeStart = <int, Object?>{};
    final Map<int, Object?> beforeEnd = <int, Object?>{};
    final List<int> ids = _ids(works);
    if (started != null) {
      beforeStart.addAll(await _before(ids, 'date_started'));
    }
    if (finished != null) {
      beforeEnd.addAll(await _before(ids, 'date_finished'));
    }
    final List<int> changed = <int>[];
    for (final Work work in works) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      final bool sameStart =
          started == null || _millis(work.dateStarted) == _millis(started);
      final bool sameEnd =
          finished == null || _millis(work.dateFinished) == _millis(finished);
      if (sameStart && sameEnd) {
        skipped[id] = 'already has this date';
        continue;
      }
      changed.add(id);
    }
    if (changed.isEmpty) {
      return _finish(
        BulkRun(label: 'set a date', skipped: skipped),
        remember: false,
      );
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    try {
      await _db.transaction<void>((Transaction txn) async {
        for (final int id in changed) {
          await txn.update(
            'works',
            <String, Object?>{
              if (started != null) 'date_started': _millis(started),
              if (finished != null) 'date_finished': _millis(finished),
              'updated_at': now,
            },
            where: 'id = ?',
            whereArgs: <Object?>[id],
          );
        }
      });
    } on Object catch (error) {
      return BulkRun(
        label: 'set a date',
        skipped: skipped,
        failed: <int, String>{
          for (final int id in changed) id: 'could not be saved: $error',
        },
      );
    }
    return _finish(BulkRun(
      label: started != null && finished != null
          ? 'set the start and finish dates'
          : started != null
              ? 'set the date started'
              : 'set the date finished',
      applied: changed,
      skipped: skipped,
      undo: BulkUndo(
        label: 'Undo: set a date',
        apply: () async {
          final int at = DateTime.now().millisecondsSinceEpoch;
          await _db.transaction<void>((Transaction txn) async {
            for (final int id in changed) {
              await txn.update(
                'works',
                <String, Object?>{
                  if (started != null) 'date_started': beforeStart[id],
                  if (finished != null) 'date_finished': beforeEnd[id],
                  'updated_at': at,
                },
                where: 'id = ?',
                whereArgs: <Object?>[id],
              );
            }
          });
        },
      ),
    ));
  }

  // ------------------------------------------------------------------ tags

  Future<int> _tagId(String name, TagKind kind, {required bool create}) async {
    final List<Map<String, Object?>> found = await _db.query(
      'tags',
      columns: <String>['id'],
      where: 'name = ? AND kind = ?',
      whereArgs: <Object?>[name.trim(), kind.dbValue],
      limit: 1,
    );
    if (found.isNotEmpty) {
      return (found.first['id']! as num).toInt();
    }
    if (!create) {
      return -1;
    }
    return _db.insert(
      'tags',
      <String, Object?>{'name': name.trim(), 'kind': kind.dbValue},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Adds one tag of my own kind (label, mood or trope) to the fics that do
  /// not have it.
  Future<BulkRun> addTag(
    List<Work> works,
    TagKind kind,
    String name,
  ) async {
    final String clean = name.trim();
    final String label = 'add the ${kind.label.toLowerCase()} "$clean"';
    if (clean.isEmpty) {
      return BulkRun(label: label);
    }
    final int tagId = await _tagId(clean, kind, create: true);
    final Map<int, String> skipped = <int, String>{};
    final List<int> added = <int>[];
    final List<int> ids = _ids(works);
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        final List<Map<String, Object?>> has = await txn.query(
          'work_tags',
          columns: <String>['work_id'],
          where: 'work_id = ? AND tag_id = ?',
          whereArgs: <Object?>[id, tagId],
          limit: 1,
        );
        if (has.isNotEmpty) {
          skipped[id] = 'already has this tag';
          continue;
        }
        final List<Map<String, Object?>> last = await txn.rawQuery(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next FROM work_tags '
          'WHERE work_id = ?',
          <Object?>[id],
        );
        await txn.insert(
          'work_tags',
          <String, Object?>{
            'work_id': id,
            'tag_id': tagId,
            'position': (last.first['next'] as num?)?.toInt() ?? 0,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        added.add(id);
      }
    });
    return _finish(BulkRun(
      label: label,
      applied: added,
      skipped: skipped,
      undo: added.isEmpty
          ? null
          : BulkUndo(
              label: 'Undo: $label',
              apply: () async {
                await _db.transaction<void>((Transaction txn) async {
                  for (final int id in added) {
                    await txn.delete(
                      'work_tags',
                      where: 'work_id = ? AND tag_id = ?',
                      whereArgs: <Object?>[id, tagId],
                    );
                  }
                });
              },
            ),
    ));
  }

  /// Removes one tag of my own kind. The tag itself stays in the list.
  Future<BulkRun> removeTag(
    List<Work> works,
    TagKind kind,
    String name,
  ) async {
    final String clean = name.trim();
    final String label = 'remove the ${kind.label.toLowerCase()} "$clean"';
    final int tagId = await _tagId(clean, kind, create: false);
    if (tagId < 0) {
      return BulkRun(label: label);
    }
    final Map<int, String> skipped = <int, String>{};
    final Map<int, int> positions = <int, int>{};
    for (final int id in _ids(works)) {
      final List<Map<String, Object?>> rows = await _db.query(
        'work_tags',
        columns: <String>['position'],
        where: 'work_id = ? AND tag_id = ?',
        whereArgs: <Object?>[id, tagId],
        limit: 1,
      );
      if (rows.isEmpty) {
        skipped[id] = 'does not have this tag';
        continue;
      }
      positions[id] = (rows.first['position'] as num?)?.toInt() ?? 0;
    }
    if (positions.isEmpty) {
      return _finish(BulkRun(label: label, skipped: skipped), remember: false);
    }
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in positions.keys) {
        await txn.delete(
          'work_tags',
          where: 'work_id = ? AND tag_id = ?',
          whereArgs: <Object?>[id, tagId],
        );
      }
    });
    return _finish(BulkRun(
      label: label,
      applied: positions.keys.toList(),
      skipped: skipped,
      undo: BulkUndo(
        label: 'Undo: $label',
        apply: () async {
          await _db.transaction<void>((Transaction txn) async {
            for (final MapEntry<int, int> entry in positions.entries) {
              await txn.insert(
                'work_tags',
                <String, Object?>{
                  'work_id': entry.key,
                  'tag_id': tagId,
                  'position': entry.value,
                },
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
            }
          });
        },
      ),
    ));
  }

  // --------------------------------------------------------------- shelves

  Future<BulkRun> addToShelf(List<Work> works, int shelfId, String name) async {
    final BulkUndo? undo = await _editor.addToShelf(shelfId, works);
    return _finish(BulkRun(
      label: 'add to the shelf "$name"',
      applied: undo == null ? const <int>[] : _ids(works),
      skipped: undo == null
          ? <int, String>{for (final int id in _ids(works)) id: 'already there'}
          : const <int, String>{},
      undo: undo,
    ));
  }

  Future<BulkRun> removeFromShelf(
    List<Work> works,
    int shelfId,
    String name,
  ) async {
    final BulkUndo? undo = await _editor.removeFromShelf(shelfId, works);
    return _finish(BulkRun(
      label: 'remove from the shelf "$name"',
      applied: undo == null ? const <int>[] : _ids(works),
      skipped: undo == null
          ? <int, String>{for (final int id in _ids(works)) id: 'not there'}
          : const <int, String>{},
      undo: undo,
    ));
  }

  /// Makes a shelf and puts the fics on it.
  Future<BulkRun> createShelfWith(List<Work> works, String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      return BulkRun(label: 'make a shelf');
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int shelfId = await _db.insert('shelves', <String, Object?>{
      'name': clean,
      'position': now,
      'created_at': now,
      'updated_at': now,
    });
    final BulkRun run = await addToShelf(works, shelfId, clean);
    return BulkRun(
      label: 'make the shelf "$clean" and add ${run.count} fics',
      applied: run.applied,
      skipped: run.skipped,
      failed: run.failed,
      undo: BulkUndo(
        label: 'Undo: make the shelf "$clean"',
        apply: () async {
          await run.undo?.apply();
          await _db.delete('shelves',
              where: 'id = ?', whereArgs: <Object?>[shelfId]);
        },
      ),
    );
  }

  // ---------------------------------------------------------- my own column

  Future<BulkRun> setColumn(
      List<Work> works, String column, String value) async {
    final BulkUndo? undo = await _editor.setCustomValue(works, column, value);
    return _finish(BulkRun(
      label: 'set "$column"',
      applied: undo == null ? const <int>[] : _ids(works),
      skipped: undo == null
          ? <int, String>{for (final int id in _ids(works)) id: 'no change'}
          : const <int, String>{},
      undo: undo,
    ));
  }

  // -------------------------------------------------------- block and trash

  /// Blocks every author of the selected fics. Blocking only hides.
  Future<BulkRun> blockAuthors(List<Work> works) async {
    final OrgStore store = OrgStore(_database, _works);
    final Set<String> names = <String>{
      for (final Work work in works)
        for (final dynamic author in work.authors)
          (author.name as String).trim(),
    }..remove('');
    for (final String name in names) {
      await store.block('author', name);
    }
    return _finish(BulkRun(
      label: 'block ${names.length} author(s)',
      applied: _ids(works),
      undo: names.isEmpty
          ? null
          : BulkUndo(
              label: 'Undo: unblock ${names.length} author(s)',
              apply: () async {
                for (final String name in names) {
                  await store.unblock('author', name);
                }
              },
            ),
    ));
  }

  /// Blocks every tag on the selected fics. Blocking only hides.
  Future<BulkRun> blockTags(List<Work> works) async {
    final OrgStore store = OrgStore(_database, _works);
    final Set<String> names = <String>{
      for (final Work work in works)
        for (final dynamic tag in work.tags)
          if (tag.kind == TagKind.freeform) (tag.name as String).trim(),
    }..remove('');
    for (final String name in names) {
      await store.block('tag', name);
    }
    return _finish(BulkRun(
      label: 'block ${names.length} tag(s)',
      applied: _ids(works),
      undo: names.isEmpty
          ? null
          : BulkUndo(
              label: 'Undo: unblock ${names.length} tag(s)',
              apply: () async {
                for (final String name in names) {
                  await store.unblock('tag', name);
                }
              },
            ),
    ));
  }

  /// Moves the fics to the trash. They leave every list, and can come back.
  Future<BulkRun> moveToTrash(List<Work> works) async {
    final List<int> already = await _trashedIds();
    final Map<int, String> skipped = <int, String>{};
    final List<int> moved = <int>[];
    for (final int id in _ids(works)) {
      if (already.contains(id)) {
        skipped[id] = 'already in the trash';
        continue;
      }
      moved.add(id);
    }
    if (moved.isEmpty) {
      return _finish(
        BulkRun(label: 'move to the trash', skipped: skipped),
        remember: false,
      );
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in moved) {
        await txn.insert(
          'trash',
          <String, Object?>{'work_id': id, 'trashed_at': now},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
    return _finish(BulkRun(
      label: 'move to the trash',
      applied: moved,
      skipped: skipped,
      undo: BulkUndo(
        label: 'Undo: put them back',
        apply: () async {
          for (final int id in moved) {
            await _db.delete('trash',
                where: 'work_id = ?', whereArgs: <Object?>[id]);
          }
        },
      ),
    ));
  }

  Future<BulkRun> restoreFromTrash(List<Work> works) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty) {
      return BulkRun(label: 'put them back');
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        await txn
            .delete('trash', where: 'work_id = ?', whereArgs: <Object?>[id]);
        // A removed sample carries a hidden marker. Clearing the trash entry
        // must clear that marker too, or the fic stays hidden.
        await txn.update(
          'works',
          <String, Object?>{'sample_removed': 0, 'updated_at': now},
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
    });
    return _finish(BulkRun(
      label: 'put them back from the trash',
      applied: ids,
      undo: BulkUndo(
        label: 'Undo: put them in the trash again',
        apply: () async {
          final int now = DateTime.now().millisecondsSinceEpoch;
          for (final int id in ids) {
            await _db.insert(
              'trash',
              <String, Object?>{'work_id': id, 'trashed_at': now},
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        },
      ),
    ));
  }

  Future<List<int>> _trashedIds() async {
    final List<Map<String, Object?>> rows =
        await _db.query('trash', columns: <String>['work_id']);
    return <int>[
      for (final Map<String, Object?> row in rows)
        (row['work_id']! as num).toInt(),
    ];
  }

  /// The fics in the trash, newest first. It reads them for the Trash screen.
  Future<List<Work>> trashed() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT w.* FROM works w JOIN trash t ON t.work_id = w.id '
      'ORDER BY t.trashed_at DESC',
    );
    if (rows.isEmpty) {
      return const <Work>[];
    }
    return <Work>[
      for (final Map<String, Object?> row in rows) Work.fromMap(row),
    ];
  }

  Future<int> trashCount() async {
    final List<Map<String, Object?>> rows =
        await _db.rawQuery('SELECT COUNT(*) AS n FROM trash');
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  // --------------------------------------------------------- copies, please

  /// The tables that belong to a fic, in the order they must come back.
  static const List<String> _copyTables = <String>[
    'works',
    'work_authors',
    'work_tags',
    'shelf_works',
    'trash',
  ];

  /// Folds the ticked copies into one fic: the details of every copy join the
  /// fic I keep, and the rows of the others go.
  ///
  /// Undo puts every row back exactly as it was, so a merge made by mistake
  /// loses nothing. AO3 is not changed.
  Future<BulkRun> mergeCopies(List<Work> works, {required int keepId}) async {
    final List<Work> copies = <Work>[
      for (final Work work in works)
        if (work.id != null) work,
    ];
    Work? keep;
    for (final Work work in copies) {
      if (work.id == keepId) {
        keep = work;
      }
    }
    final List<Work> others = <Work>[
      for (final Work work in copies)
        if (work.id != keepId) work,
    ];
    if (keep == null || others.isEmpty) {
      return BulkRun(
        label: 'merge the copies',
        skipped: <int, String>{
          for (final Work work in copies) work.id!: 'there is no other copy',
        },
      );
    }
    final List<int> ids = <int>[for (final Work work in copies) work.id!];
    final Map<String, List<Map<String, Object?>>> before = await _snapshot(ids);
    await DuplicateMerger.fromAppDatabase(_database).merge(keep, others);
    return _finish(BulkRun(
      label: 'merge ${others.length} copies into "${keep.title}"',
      applied: <int>[for (final Work work in others) work.id!],
      undo: BulkUndo(
        label: 'Undo: split the copies again',
        apply: () => _restoreSnapshot(before),
      ),
    ));
  }

  Future<Map<String, List<Map<String, Object?>>>> _snapshot(
    List<int> ids,
  ) async {
    final Map<String, List<Map<String, Object?>>> out =
        <String, List<Map<String, Object?>>>{};
    for (final String table in _copyTables) {
      final String column = table == 'works' ? 'id' : 'work_id';
      final List<Map<String, Object?>> rows = <Map<String, Object?>>[];
      for (int start = 0; start < ids.length; start += 400) {
        final List<int> slice = ids.sublist(
          start,
          (start + 400) > ids.length ? ids.length : start + 400,
        );
        rows.addAll(await _db.query(
          table,
          where:
              '$column IN (${List<String>.filled(slice.length, '?').join(',')})',
          whereArgs: slice,
        ));
      }
      out[table] = rows;
    }
    return out;
  }

  Future<void> _restoreSnapshot(
    Map<String, List<Map<String, Object?>>> before,
  ) async {
    // A merge can also add rows to the kept work (tags and authors of a copy),
    // so every row of every copy is dropped before the old rows come back.
    final List<int> ids = <int>[
      for (final Map<String, Object?> row
          in before['works'] ?? const <Map<String, Object?>>[])
        if (row['id'] is num) (row['id']! as num).toInt(),
    ];
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        for (final String table in _copyTables) {
          if (table == 'works') {
            continue;
          }
          await txn
              .delete(table, where: 'work_id = ?', whereArgs: <Object?>[id]);
        }
      }
      for (final String table in _copyTables) {
        for (final Map<String, Object?> row
            in before[table] ?? const <Map<String, Object?>>[]) {
          if (table == 'works') {
            final Map<String, Object?> fields = Map<String, Object?>.of(row)
              ..remove('id');
            await txn.insert(
              table,
              row,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            await txn.update(
              table,
              fields,
              where: 'id = ?',
              whereArgs: <Object?>[row['id']],
            );
          } else {
            await txn.insert(
              table,
              row,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });
  }

  // ------------------------------------------------------------ random pick

  /// Keeps the fics out of the random pick, or puts them back in.
  Future<BulkRun> setHiddenFromPicks(
    List<Work> works, {
    required bool hidden,
  }) async {
    final PickHideStore store = PickHideStore(_settings);
    final List<int> ids = _ids(works);
    final Set<int> changed = await store.setHidden(ids, hidden: hidden);
    return _finish(BulkRun(
      label: hidden ? 'hide from the random pick' : 'show in the random pick',
      applied: changed.toList(),
      skipped: <int, String>{
        for (final int id in ids)
          if (!changed.contains(id))
            id: hidden ? 'already hidden' : 'was not hidden',
      },
      undo: changed.isEmpty
          ? null
          : BulkUndo(
              label: hidden
                  ? 'Undo: show them in the random pick again'
                  : 'Undo: hide them from the random pick',
              apply: () async {
                final Set<int> now = await store.ids();
                if (hidden) {
                  now.removeAll(changed);
                } else {
                  now.addAll(changed);
                }
                await store.save(now);
              },
            ),
    ));
  }

  // ------------------------------------------------------------- gone flag

  /// Clears the "gone from AO3" mark. Only the mark goes: the fic stays.
  Future<BulkRun> clearGoneCheck(List<Work> works) async {
    final GoneCheckStore store = GoneCheckStore(_settings);
    final List<int> ids = _ids(works);
    final Map<int, GoneCheck> removed = await store.clear(ids);
    return _finish(BulkRun(
      label: 'clear the "gone from AO3" mark on',
      applied: removed.keys.toList(),
      skipped: <int, String>{
        for (final int id in ids)
          if (!removed.containsKey(id)) id: 'has no mark',
      },
      undo: removed.isEmpty
          ? null
          : BulkUndo(
              label: 'Undo: put the mark back',
              apply: () => store.restore(removed),
            ),
    ));
  }

  // --------------------------------------------------- files on this device

  /// Copies the best saved file of each fic into a folder my e-reader reads.
  /// A fic without a saved file is skipped, with the reason AO3 or the file
  /// gave. A copy cannot be undone, so no Undo is offered.
  Future<BulkRun> sendToEreader(
    List<Work> works, {
    required DownloadService downloads,
    required EreaderTarget target,
    required String folder,
  }) async {
    final Map<int, String> skipped = <int, String>{};
    final List<int> copied = <int>[];
    for (final Work work in works) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      final String message =
          await downloads.sendToEreader(work, target, folder);
      if (message.startsWith('Copied')) {
        copied.add(id);
      } else {
        skipped[id] = message;
      }
    }
    return _finish(BulkRun(
      label: 'copy to my ${target.name}',
      applied: copied,
      skipped: skipped,
    ));
  }

  /// Puts the ticked fics on the download queue. The queue keeps going after
  /// this screen closes, and the Downloads screen shows the progress.
  Future<BulkRun> queueDownloads(
    List<Work> works, {
    required DownloadQueue queue,
    required List<DownloadFormat> formats,
  }) async {
    final Map<int, String> skipped = <int, String>{};
    final List<Work> ready = <Work>[];
    for (final Work work in works) {
      final int? id = work.id;
      if (id == null) {
        continue;
      }
      if (work.isExternal) {
        skipped[id] = 'an external bookmark has no file on AO3';
        continue;
      }
      ready.add(work);
    }
    if (ready.isEmpty || formats.isEmpty) {
      return BulkRun(label: 'start a download', skipped: skipped);
    }
    final int jobId = await queue.createJob(
      works: ready,
      formats: formats,
      kind: DownloadSource.mass,
    );
    unawaited(queue.start(jobId));
    return _finish(BulkRun(
      label: 'start the download of',
      applied: <int>[for (final Work work in ready) work.id!],
      skipped: skipped,
    ));
  }
}
