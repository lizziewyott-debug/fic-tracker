/// Database behaviour: schema, versions, the restore guard and 10,000 works.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  test('a new library gets version 1 and the tables it needs', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);

    final List<Map<String, Object?>> versionRows =
        await library.database.db.rawQuery('PRAGMA user_version');
    expect(versionRows.first.values.first, kSchemaVersion);

    final List<Map<String, Object?>> tables =
        await library.database.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
    );
    final Set<String> names =
        tables.map((Map<String, Object?> r) => r['name']! as String).toSet();
    expect(
      names,
      containsAll(<String>[
        'works',
        'authors',
        'tags',
        'work_authors',
        'work_tags',
        'settings',
        'backup_log',
        'schema_migrations',
      ]),
    );
  });

  test('a work keeps its tag order and can be found again', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);

    final Work work = SampleData.generate(1).first;
    final int id = await library.workDao.insert(work);
    final Work? found = await library.workDao.findById(id);

    expect(found, isNotNull);
    expect(found!.title, work.title);
    expect(found.authors.first.name, work.authors.first.name);
    expect(
      found.tags.map((Tag t) => t.name).toList(),
      work.tags.map((Tag t) => t.name).toList(),
    );
    expect(found.mainPairing?.name, work.mainPairing?.name);
    expect(found.ao3Id, work.ao3Id);

    final Work? byAo3 = await library.workDao.findByAo3Id(work.ao3Id!);
    expect(byAo3?.id, id);
  });

  test('search, filters and sorting narrow the list', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);

    await library.workDao.insertMany(SampleData.generate(120, randomSeed: 5));

    // The default view hides works AO3 removed or I hid, so it is below 120.
    final int visible = await library.workDao.count(const WorkQuery());
    final int all =
        await library.workDao.count(const WorkQuery(showDeleted: true));
    expect(all, 120);
    expect(visible, lessThanOrEqualTo(all));
    expect(visible, greaterThan(100));

    final Work sample =
        (await library.workDao.list(const WorkQuery(limit: 1))).first;
    final String word = sample.title.split(' ').first;
    final List<Work> searched =
        await library.workDao.list(WorkQuery(search: word, limit: 200));
    expect(searched, isNotEmpty);
    expect(
      searched.every((Work w) =>
          w.title.toLowerCase().contains(word.toLowerCase()) ||
          w.authorLine.toLowerCase().contains(word.toLowerCase()) ||
          w.tags.any(
              (Tag t) => t.name.toLowerCase().contains(word.toLowerCase())) ||
          (w.notes ?? '').toLowerCase().contains(word.toLowerCase()) ||
          (w.summary ?? '').toLowerCase().contains(word.toLowerCase())),
      isTrue,
    );

    final int reading = await library.workDao.count(
      const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.reading}),
    );
    expect(reading, greaterThan(0));
    expect(reading, lessThan(all));
    expect(
      await library.workDao.count(
        const WorkQuery(
            showDeleted: true,
            statuses: <ReadingStatus>{ReadingStatus.reading}),
      ),
      greaterThanOrEqualTo(reading),
    );

    final List<Work> sorted = await library.workDao.list(
      const WorkQuery(sort: WorkSort.title, ascending: true, limit: 200),
    );
    final List<String> titles =
        sorted.map((Work w) => w.title.toLowerCase()).toList();
    final List<String> copy = List<String>.of(titles)..sort();
    expect(titles, copy);

    final int favorites =
        await library.workDao.count(const WorkQuery(favoritesOnly: true));
    expect(favorites, greaterThan(0));
  });

  test('a failed version step puts the old copy back and keeps the data',
      () async {
    final TestLibrary library = await TestLibrary.open();
    await library.workDao.insertMany(SampleData.generate(12, randomSeed: 2));
    final int before = await library.workDao.totalCount();
    final String path = library.database.filePath;
    await library.database.close();

    // The next version has a broken statement, as a bad update would.
    const List<MigrationStep> broken = <MigrationStep>[
      MigrationStep(
          kSchemaVersion + 1,
          <String>[
            'ALTER TABLE works ADD COLUMN shelf TEXT',
            'CREATE TABLE oops(',
          ],
          title: 'broken'),
    ];
    final AppDatabase upgraded = AppDatabase(
      filePath: path,
      factory: library.database.factory,
      schemaVersion: kSchemaVersion + 1,
      migrationSteps: broken,
    );

    await expectLater(
      upgraded.open(),
      throwsA(isA<DatabaseMigrationFailure>()),
    );
    expect(upgraded.isOpen, isTrue);
    expect(upgraded.lastRestoreNote, isNotNull);

    final List<Map<String, Object?>> versionRows =
        await upgraded.db.rawQuery('PRAGMA user_version');
    expect(
      versionRows.first.values.first,
      kSchemaVersion,
      reason: 'the old version must stay',
    );

    final List<Map<String, Object?>> rows =
        await upgraded.db.rawQuery('SELECT COUNT(*) AS n FROM works');
    expect(rows.first['n'], before);

    final Directory safety =
        Directory(p.join(p.dirname(path), 'migration-safety'));
    expect(safety.existsSync(), isTrue);
    expect(
      safety
          .listSync()
          .whereType<File>()
          .where((File f) => f.path.endsWith('.sqlite')),
      isNotEmpty,
      reason: 'a safety copy must be kept',
    );

    await upgraded.close();
    await library.directory.delete(recursive: true);
  });

  test('10,000 works load, search and sort quickly', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);

    final Stopwatch insert = Stopwatch()..start();
    await library.workDao
        .insertMany(SampleData.generate(10000, randomSeed: 11));
    insert.stop();
    // ignore: avoid_print
    print('10,000 works inserted in ${insert.elapsedMilliseconds} ms');

    final int total = await library.workDao.totalCount();
    expect(total, 10000);

    final Stopwatch firstPage = Stopwatch()..start();
    final List<Work> page = await library.workDao.list(
      const WorkQuery(sort: WorkSort.updated, limit: 200),
    );
    firstPage.stop();
    // ignore: avoid_print
    print('first page of 200 in ${firstPage.elapsedMilliseconds} ms');
    expect(page.length, 200);
    expect(firstPage.elapsedMilliseconds, lessThan(1500));

    final Stopwatch search = Stopwatch()..start();
    final List<Work> hits =
        await library.workDao.list(const WorkQuery(search: 'the', limit: 200));
    search.stop();
    // ignore: avoid_print
    print(
        'search across 10,000 in ${search.elapsedMilliseconds} ms, ${hits.length} hits');
    expect(search.elapsedMilliseconds, lessThan(1500));

    final Stopwatch filter = Stopwatch()..start();
    final int unread = await library.workDao.count(
      const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.unread}),
    );
    filter.stop();
    // ignore: avoid_print
    print('status count in ${filter.elapsedMilliseconds} ms, $unread unread');
    expect(filter.elapsedMilliseconds, lessThan(1500));

    final Stopwatch sortByWords = Stopwatch()..start();
    await library.workDao.list(
      const WorkQuery(sort: WorkSort.words, ascending: false, limit: 200),
    );
    sortByWords.stop();
    // ignore: avoid_print
    print('sort by words in ${sortByWords.elapsedMilliseconds} ms');
    expect(sortByWords.elapsedMilliseconds, lessThan(1500));

    expect(insert.elapsedMilliseconds, lessThan(180000));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
