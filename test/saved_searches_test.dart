/// Saved searches: saved, read back, applied and deleted. One damaged row must
/// not hide the rest.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/ui/library/saved_search_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late SavedSearchStore store;

  setUpAll(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_saved_searches_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    store = SavedSearchStore(database.db);
  });

  tearDownAll(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  setUp(() async {
    await database.db.delete('saved_searches');
  });

  test('a saved search comes back with its tags, mode and sort', () async {
    const WorkQuery query = WorkQuery(
      allTags: <String>{'Slow Burn', 'Fluff'},
      excludedTags: <String>{'Major Character Death'},
      tagMatchAll: true,
      sort: WorkSort.words,
      ascending: false,
    );
    await store.add('Cosy and long', query);

    final List<SavedSearch> all = await store.all();
    expect(all, hasLength(1));
    final SavedSearch search = all.single;
    expect(search.name, 'Cosy and long');
    expect(search.allTags, <String>{'Slow Burn', 'Fluff'});
    expect(search.excludedTags, <String>{'Major Character Death'});
    expect(search.tagMatchAll, isTrue);
    expect(search.sort, WorkSort.words);
    expect(search.ascending, isFalse);
  });

  test('applying a saved search sets every tag field and the sort', () async {
    await store.add(
      'Any or not',
      const WorkQuery(
        tags: <String>{'Fluff'},
        excludedTags: <String>{'Angst'},
        tagMatchAll: false,
        sort: WorkSort.title,
      ),
    );
    final SavedSearch search = (await store.all()).single;

    final WorkQuery applied = search.applyTo(
      const WorkQuery(allTags: <String>{'Old'}, sort: WorkSort.added),
    );
    expect(applied.allTags, isEmpty);
    expect(applied.tags, <String>{'Fluff'});
    expect(applied.excludedTags, <String>{'Angst'});
    expect(applied.tagMatchAll, isFalse);
    expect(applied.sort, WorkSort.title);
  });

  test('newest first', () async {
    await database.db.insert('saved_searches', <String, Object?>{
      'name': 'Older',
      'filter_json': '{"allTags":["A"],"tagMatchAll":true}',
      'created_at': 1000,
    });
    await database.db.insert('saved_searches', <String, Object?>{
      'name': 'Newer',
      'filter_json': '{"allTags":["B"],"tagMatchAll":true}',
      'created_at': 2000,
    });
    final List<SavedSearch> all = await store.all();
    expect(all.map((SavedSearch s) => s.name), <String>['Newer', 'Older']);
  });

  test('a damaged row is left out, the good rows still show', () async {
    await database.db.insert('saved_searches', <String, Object?>{
      'name': 'Broken',
      'filter_json': 'not json at all',
      'created_at': 1,
    });
    await database.db.insert('saved_searches', <String, Object?>{
      'name': 'Good',
      'filter_json': '{"allTags":["A"],"tagMatchAll":true}',
      'created_at': 2,
    });
    final List<SavedSearch> all = await store.all();
    expect(all.map((SavedSearch s) => s.name), <String>['Good']);
  });

  test('deleting removes that search only', () async {
    final int first =
        await store.add('One', const WorkQuery(tags: <String>{'A'}));
    await store.add('Two', const WorkQuery(tags: <String>{'B'}));
    await store.delete(first);

    final List<SavedSearch> all = await store.all();
    expect(all, hasLength(1));
    expect(all.single.name, 'Two');
  });

  test('the summary names the tags and the sort', () async {
    await store.add(
      'Mixed',
      const WorkQuery(
        allTags: <String>{'A'},
        excludedTags: <String>{'B'},
        tagMatchAll: true,
        sort: WorkSort.title,
      ),
    );
    final SavedSearch search = (await store.all()).single;
    expect(search.summary, contains('All of these: A'));
    expect(search.summary, contains('Not: B'));
    expect(search.summary, contains('Sort:'));
  });
}
