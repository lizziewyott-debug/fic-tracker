/// Database upgrades: an old library file opens at the current version and
/// keeps every row it had.
///
/// The file is built the way the first release built it (version 1, the first
/// set of create statements) with made-up works in it, then opened through
/// [AppDatabase], which runs every later version step. Nothing here touches a
/// real library or the network.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The three made-up works in the old file: id, AO3 id, title, how far I read.
const List<List<Object>> _oldWorks = <List<Object>>[
  <Object>[1, '9100001', 'The Lighthouse Keeper', 'read'],
  <Object>[2, '9100002', 'A Map of Small Rooms', 'reading'],
  <Object>[3, '9100003', 'Six Kettles', 'unread'],
];

/// Writes a version 1 library file with made-up rows, then closes it.
Future<String> buildOldLibrary(Directory directory) async {
  final String path = p.join(directory.path, 'old_library.sqlite');
  final Database old = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (Database db, int version) async {
        for (final String statement in kCreateStatements) {
          await db.execute(statement);
        }
        await db.insert('schema_migrations', <String, Object?>{
          'version': 1,
          'applied_at': 1600000000000,
        });
      },
    ),
  );

  final int author = await old.insert('authors', <String, Object?>{
    'name': 'Made-up Author',
  });
  final int tag = await old.insert('tags', <String, Object?>{
    'name': 'Found Family',
    'kind': 'tag',
  });
  for (final List<Object> row in _oldWorks) {
    final int id = row[0] as int;
    await old.insert('works', <String, Object?>{
      'id': id,
      'ao3_id': row[1],
      'title': row[2],
      'summary': 'A summary that was written before any upgrade.',
      'word_count': 1000 * id,
      'chapters_posted': id,
      'chapters_total': id,
      'work_status': 'complete',
      'reading_status': row[3],
      'notes': 'A note from the old library, work $id.',
      'created_at': 1600000000000 + id,
      'updated_at': 1600000000000 + id,
    });
    await old.insert('work_authors', <String, Object?>{
      'work_id': id,
      'author_id': author,
      'position': 0,
    });
    await old.insert('work_tags', <String, Object?>{
      'work_id': id,
      'tag_id': tag,
      'position': 0,
    });
  }
  await old.insert('settings', <String, Object?>{
    'key': 'theme.mode',
    'value': 'dark',
  });

  await old.close();
  return path;
}

void main() {
  test('an old library with works in it opens at the current version',
      () async {
    sqfliteFfiInit();
    final Directory directory =
        await Directory.systemTemp.createTemp('fic_upgrade_test_');
    addTearDown(() async {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    });

    final String path = await buildOldLibrary(directory);
    final Database probe = await databaseFactoryFfi.openDatabase(path);
    final List<Map<String, Object?>> probeVersion =
        await probe.rawQuery('PRAGMA user_version');
    expect(probeVersion.first.values.first, 1,
        reason: 'the file must start at version 1');
    await probe.close();

    final AppDatabase upgraded = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
    );
    await upgraded.open();
    addTearDown(upgraded.close);

    final List<Map<String, Object?>> versionRows =
        await upgraded.db.rawQuery('PRAGMA user_version');
    expect(versionRows.first.values.first, kSchemaVersion);
    expect(upgraded.lastRestoreNote, isNull);

    // Every work, its note, its author, its tag and my setting are still here.
    final List<Map<String, Object?>> works = await upgraded.db.rawQuery(
      'SELECT id, title, notes, reading_status FROM works ORDER BY id',
    );
    expect(works, hasLength(_oldWorks.length));
    for (int i = 0; i < _oldWorks.length; i++) {
      expect(works[i]['title'], _oldWorks[i][2]);
      expect(works[i]['notes'], 'A note from the old library, work ${i + 1}.');
      expect(works[i]['reading_status'], _oldWorks[i][3]);
    }

    final List<Map<String, Object?>> authors =
        await upgraded.db.rawQuery('SELECT name FROM authors');
    expect(authors.map((Map<String, Object?> r) => r['name']),
        contains('Made-up Author'));
    final List<Map<String, Object?>> tags = await upgraded.db.rawQuery(
      'SELECT t.name FROM tags t '
      'JOIN work_tags wt ON wt.tag_id = t.id WHERE wt.work_id = 2',
    );
    expect(tags.map((Map<String, Object?> r) => r['name']),
        contains('Found Family'));
    expect(
        await upgraded.db.query('settings',
            where: 'key = ?', whereArgs: <Object?>['theme.mode']),
        hasLength(1));

    // The steps added the tables and columns later releases need.
    final Set<String> tables = (await upgraded.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((Map<String, Object?> r) => r['name']! as String)
        .toSet();
    expect(
      tables,
      containsAll(<String>[
        'sync_runs',
        'notices',
        'downloads',
        'bookmark_tag_edits',
        'shelves',
        'shelf_works',
        'file_text',
        'trash',
        'reading_plans',
        'bookmark_conflicts',
      ]),
    );
    final Set<String> columns = (await upgraded.db.rawQuery(
      'PRAGMA table_info(works)',
    ))
        .map((Map<String, Object?> r) => r['name']! as String)
        .toSet();
    expect(
      columns,
      containsAll(<String>[
        'bookmark_id',
        'local_overrides',
        'sync_id',
        'bookmark_notes',
        'bookmark_created_at',
        'bookmark_tags_ao3',
        'bookmark_notes_ao3',
      ]),
    );

    // Every version is stamped, and the file before the change is kept.
    final List<Map<String, Object?>> stamps = await upgraded.db
        .rawQuery('SELECT version FROM schema_migrations ORDER BY version');
    expect(
      stamps.map((Map<String, Object?> r) => r['version']),
      <int>[for (int v = 1; v <= kSchemaVersion; v++) v],
    );
    expect(
      Directory(p.join(p.dirname(path), 'migration-safety')).existsSync(),
      isTrue,
    );
  });

  test('a work from the old library is found by its AO3 link afterwards',
      () async {
    sqfliteFfiInit();
    final Directory directory =
        await Directory.systemTemp.createTemp('fic_upgrade_test_');
    addTearDown(() async {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    });

    final String path = await buildOldLibrary(directory);
    final AppDatabase upgraded = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
    );
    await upgraded.open();
    addTearDown(upgraded.close);

    final WorkDao works = WorkDao.fromAppDatabase(upgraded);
    final Work? found = await works.findByAo3Id('9100002');

    expect(found, isNotNull);
    expect(found!.title, 'A Map of Small Rooms');
    expect(found.notes, 'A note from the old library, work 2.');
    expect(found.authors.first.name, 'Made-up Author');
    expect(found.tags.map((Tag tag) => tag.name), contains('Found Family'));
    expect(await works.totalCount(), _oldWorks.length);
  });
}
