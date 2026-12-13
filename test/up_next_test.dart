/// The short Up next queue: order, moving, and one row per fic.
library;

import 'package:fic_tracker/core/reading/up_next_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  test('fics are added at the end and appear once', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final List<Work> works = SampleData.generate(3, randomSeed: 61);
    await library.workDao.insertMany(works);
    final List<Work> saved = await library.workDao.all();
    final UpNextStore queue = UpNextStore.fromAppDatabase(library.database);

    expect(await queue.add(saved[0].id!), isTrue);
    expect(await queue.add(saved[1].id!), isTrue);
    expect(await queue.add(saved[0].id!), isFalse,
        reason: 'the same fic is not added twice');
    expect(await queue.count(), 2);

    final List<UpNextEntry> entries = await queue.entries();
    expect(entries.map((UpNextEntry e) => e.workId), <int>[
      saved[0].id!,
      saved[1].id!,
    ]);
    expect(entries.first.position, 0);
    expect(entries.last.position, 1);
  });

  test('a drag moves one fic and renumbers the queue', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 62));
    final List<Work> saved = await library.workDao.all();
    final UpNextStore queue = UpNextStore.fromAppDatabase(library.database);
    for (final Work work in saved) {
      await queue.add(work.id!);
    }

    await queue.move(saved[2].id!, 0);
    List<UpNextEntry> entries = await queue.entries();
    expect(entries.map((UpNextEntry e) => e.workId), <int>[
      saved[2].id!,
      saved[0].id!,
      saved[1].id!,
    ]);
    expect(entries.map((UpNextEntry e) => e.position), <int>[0, 1, 2]);

    await queue.move(saved[2].id!, 99);
    entries = await queue.entries();
    expect(entries.last.workId, saved[2].id!);
  });

  test('removing a fic leaves the rest in order', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 63));
    final List<Work> saved = await library.workDao.all();
    final UpNextStore queue = UpNextStore.fromAppDatabase(library.database);
    for (final Work work in saved) {
      await queue.add(work.id!);
    }

    await queue.remove(saved[1].id!);
    final List<UpNextEntry> entries = await queue.entries();
    expect(entries.length, 2);
    expect(entries.map((UpNextEntry e) => e.workId), <int>[
      saved[0].id!,
      saved[2].id!,
    ]);
    expect(await queue.contains(saved[1].id!), isFalse);
  });

  test('a fic removed from the library leaves the queue', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 64));
    final List<Work> saved = await library.workDao.all();
    final UpNextStore queue = UpNextStore.fromAppDatabase(library.database);
    await queue.add(saved.first.id!);

    await library.database.db.delete('works',
        where: 'id = ?', whereArgs: <Object?>[saved.first.id!]);
    expect(await queue.count(), 0, reason: 'the row goes with the fic');
  });
}
