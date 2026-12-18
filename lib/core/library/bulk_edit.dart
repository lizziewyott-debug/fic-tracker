/// Changes many works at once, in one database transaction, and can undo it.
///
/// Nothing here deletes a work, a bookmark or a note. Every action keeps the
/// previous values in memory, so "Undo" can put them back in this session.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/work.dart';
import '../sync/status_choice_store.dart';
import 'library_columns.dart';

/// What an action changed, and how to change it back.
class BulkUndo {
  BulkUndo({required this.label, required this.apply});

  /// Words for the button, such as "Undo: set Reading status".
  final String label;

  /// Puts the previous values back. It runs in one transaction.
  final Future<void> Function() apply;
}

/// The store for bulk changes.
class BulkEditor {
  BulkEditor(this._database, this._works, this._columns);

  final AppDatabase _database;
  final WorkDao _works;
  final LibraryColumnStore _columns;

  Database get _db => _database.db;

  List<int> _ids(List<Work> works) => <int>[
        for (final Work work in works)
          if (work.id != null) work.id!,
      ];

  /// Writes the same fields to many works at once.
  Future<void> _write(List<int> ids, Map<String, Object?> fields) async {
    if (ids.isEmpty || fields.isEmpty) {
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        await txn.update(
          'works',
          <String, Object?>{...fields, 'updated_at': now},
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
    });
  }

  /// Reads a column for many works, so Undo knows what was there.
  Future<Map<int, Object?>> _before(List<int> ids, String column) async {
    final Map<int, Object?> values = <int, Object?>{};
    if (ids.isEmpty) {
      return values;
    }
    final List<Map<String, Object?>> rows = await _db.query(
      'works',
      columns: <String>['id', column],
      where: 'id IN (${List<String>.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
    for (final Map<String, Object?> row in rows) {
      values[row['id']! as int] = row[column];
    }
    return values;
  }

  Future<BulkUndo?> _simple({
    required List<Work> works,
    required String column,
    required Object? value,
    required String action,
  }) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty) {
      return null;
    }
    final Map<int, Object?> before = await _before(ids, column);
    await _write(ids, <String, Object?>{column: value});
    return _restore(column, before, action);
  }

  BulkUndo _restore(String column, Map<int, Object?> before, String action) {
    return BulkUndo(
      label: 'Undo: $action',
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

  Future<BulkUndo?> setReadingStatus(
      List<Work> works, ReadingStatus status) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty) {
      return null;
    }
    final SettingsDao settings = SettingsDao.fromAppDatabase(_database);
    Set<int> answeredBefore = <int>{};
    try {
      answeredBefore = await StatusChoiceStore(settings).answered();
    } on Object {
      // The status is still saved; Undo may leave a marker behind.
    }
    final Map<int, Object?> before = await _before(ids, 'reading_status');
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        await txn.update(
          'works',
          <String, Object?>{
            'reading_status': status.dbValue,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
    });
    final BulkUndo undo = _restore('reading_status', before, 'reading status');
    await rememberManualChoice(settings, ids);
    final List<int> added = ids
        .where((int id) => !answeredBefore.contains(id))
        .toList(growable: false);
    if (added.isEmpty) {
      return undo;
    }
    return BulkUndo(
      label: undo.label,
      apply: () async {
        await undo.apply();
        try {
          await StatusChoiceStore(settings).forget(added);
        } on Object {
          // The status is back. A marker left behind is only a convenience.
        }
      },
    );
  }

  Future<BulkUndo?> setWorkStatus(List<Work> works, WorkStatus status) =>
      _simple(
        works: works,
        column: 'work_status',
        value: status.dbValue,
        action: 'work status',
      );

  Future<BulkUndo?> setPriority(List<Work> works, Priority priority) => _simple(
        works: works,
        column: 'tbr_priority',
        value: priority.dbValue,
        action: 'priority',
      );

  Future<BulkUndo?> setRating(List<Work> works, int? rating) => _simple(
        works: works,
        column: 'personal_rating',
        value: rating,
        action: 'rating',
      );

  Future<BulkUndo?> setFavourite(List<Work> works, bool favourite) => _simple(
        works: works,
        column: 'is_favorite',
        value: favourite ? 1 : 0,
        action: favourite ? 'favourite' : 'not favourite',
      );

  // ------------------------------------------------------------------ labels

  Future<int> _tagId(String name, {required bool create}) async {
    final List<Map<String, Object?>> found = await _db.query(
      'tags',
      columns: <String>['id'],
      where: 'name = ? AND kind = ?',
      whereArgs: <Object?>[name.trim(), TagKind.customLabel.dbValue],
      limit: 1,
    );
    if (found.isNotEmpty) {
      return found.first['id']! as int;
    }
    if (!create) {
      return -1;
    }
    return _db.insert(
      'tags',
      <String, Object?>{
        'name': name.trim(),
        'kind': TagKind.customLabel.dbValue,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Adds one label to every chosen work that does not already have it.
  Future<BulkUndo?> addLabel(List<Work> works, String label) async {
    final String clean = label.trim();
    final List<int> ids = _ids(works);
    if (clean.isEmpty || ids.isEmpty) {
      return null;
    }
    final int tagId = await _tagId(clean, create: true);
    final List<int> added = <int>[];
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
          continue;
        }
        final List<Map<String, Object?>> last = await txn.rawQuery(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next FROM work_tags '
          'WHERE work_id = ?',
          <Object?>[id],
        );
        final int position = (last.first['next'] as num?)?.toInt() ?? 0;
        await txn.insert(
          'work_tags',
          <String, Object?>{
            'work_id': id,
            'tag_id': tagId,
            'position': position,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        added.add(id);
      }
    });
    if (added.isEmpty) {
      return null;
    }
    return BulkUndo(
      label: 'Undo: add label "$clean"',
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
    );
  }

  /// Removes one label. The tag itself stays in the list of my labels.
  Future<BulkUndo?> removeLabel(List<Work> works, String label) async {
    final String clean = label.trim();
    final List<int> ids = _ids(works);
    if (clean.isEmpty || ids.isEmpty) {
      return null;
    }
    final int tagId = await _tagId(clean, create: false);
    if (tagId < 0) {
      return null;
    }
    final Map<int, int> positions = <int, int>{};
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        final List<Map<String, Object?>> rows = await txn.query(
          'work_tags',
          columns: <String>['position'],
          where: 'work_id = ? AND tag_id = ?',
          whereArgs: <Object?>[id, tagId],
          limit: 1,
        );
        if (rows.isEmpty) {
          continue;
        }
        positions[id] = (rows.first['position'] as num?)?.toInt() ?? 0;
        await txn.delete(
          'work_tags',
          where: 'work_id = ? AND tag_id = ?',
          whereArgs: <Object?>[id, tagId],
        );
      }
    });
    if (positions.isEmpty) {
      return null;
    }
    return BulkUndo(
      label: 'Undo: remove label "$clean"',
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
    );
  }

  // ------------------------------------------------------------------ shelves

  Future<BulkUndo?> addToShelf(int shelfId, List<Work> works) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty) {
      return null;
    }
    final List<int> added = <int>[];
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      final List<Map<String, Object?>> last = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) + 1 AS next FROM shelf_works '
        'WHERE shelf_id = ?',
        <Object?>[shelfId],
      );
      int position = (last.first['next'] as num?)?.toInt() ?? 0;
      for (final int id in ids) {
        final List<Map<String, Object?>> has = await txn.query(
          'shelf_works',
          columns: <String>['work_id'],
          where: 'shelf_id = ? AND work_id = ?',
          whereArgs: <Object?>[shelfId, id],
          limit: 1,
        );
        if (has.isNotEmpty) {
          continue;
        }
        await txn.insert(
          'shelf_works',
          <String, Object?>{
            'shelf_id': shelfId,
            'work_id': id,
            'position': position++,
            'added_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        added.add(id);
      }
    });
    if (added.isEmpty) {
      return null;
    }
    return BulkUndo(
      label: 'Undo: add to shelf',
      apply: () async {
        await _db.transaction<void>((Transaction txn) async {
          for (final int id in added) {
            await txn.delete(
              'shelf_works',
              where: 'shelf_id = ? AND work_id = ?',
              whereArgs: <Object?>[shelfId, id],
            );
          }
        });
      },
    );
  }

  Future<BulkUndo?> removeFromShelf(int shelfId, List<Work> works) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty) {
      return null;
    }
    final Map<int, int> positions = <int, int>{};
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        final List<Map<String, Object?>> rows = await txn.query(
          'shelf_works',
          columns: <String>['position'],
          where: 'shelf_id = ? AND work_id = ?',
          whereArgs: <Object?>[shelfId, id],
          limit: 1,
        );
        if (rows.isEmpty) {
          continue;
        }
        positions[id] = (rows.first['position'] as num?)?.toInt() ?? 0;
        await txn.delete(
          'shelf_works',
          where: 'shelf_id = ? AND work_id = ?',
          whereArgs: <Object?>[shelfId, id],
        );
      }
    });
    if (positions.isEmpty) {
      return null;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    return BulkUndo(
      label: 'Undo: remove from shelf',
      apply: () async {
        await _db.transaction<void>((Transaction txn) async {
          for (final MapEntry<int, int> entry in positions.entries) {
            await txn.insert(
              'shelf_works',
              <String, Object?>{
                'shelf_id': shelfId,
                'work_id': entry.key,
                'position': entry.value,
                'added_at': now,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        });
      },
    );
  }

  // ------------------------------------------------------------ my own column

  Future<BulkUndo?> setCustomValue(
      List<Work> works, String column, String value) async {
    final List<int> ids = _ids(works);
    if (ids.isEmpty || column.trim().isEmpty) {
      return null;
    }
    final Map<int, String> before = <int, String>{};
    for (final int id in ids) {
      before[id] = (await _columns.valuesFor(id))[column] ?? '';
    }
    for (final int id in ids) {
      await _columns.setValue(id, column, value);
    }
    return BulkUndo(
      label: 'Undo: set "$column"',
      apply: () async {
        for (final MapEntry<int, String> entry in before.entries) {
          await _columns.setValue(entry.key, column, entry.value);
        }
      },
    );
  }

  /// Says how many works an action would change, so the dialog can name it.
  static int count(List<Work> works) =>
      works.where((Work work) => work.id != null).length;

  /// Reads one work again after a bulk change, for the screen to show it.
  Future<Work?> read(int id) => _works.findById(id);
}
