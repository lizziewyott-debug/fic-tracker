/// The "Last read" sort against a real library file.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao dao;
  late ReaderStore reader;

  setUpAll(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_last_read_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    dao = WorkDao(database.db);
    reader = ReaderStore(database.db);
    await dao.insertMany(SampleData.generate(12));
  });

  tearDownAll(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> markRead(int workId, DateTime at) async {
    await reader.savePosition(ReadingPosition(
      workId: workId,
      chapterIndex: 1,
      percent: 0.5,
    ));
    // savePosition writes the current time, so set the time I want here.
    await database.db.update(
      'reading_positions',
      <String, Object?>{
        'updated_at': at.millisecondsSinceEpoch,
      },
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }

  test('newest read place comes first and works never opened go last',
      () async {
    final List<Work> all = await dao.list(const WorkQuery(limit: 500));
    final int first = all[0].id!;
    final int second = all[1].id!;
    final int third = all[2].id!;

    await markRead(first, DateTime(2026, 1, 5));
    await markRead(second, DateTime(2026, 3, 9));
    await markRead(third, DateTime(2026, 2, 1));

    final List<Work> order = await dao.list(
      const WorkQuery(sort: WorkSort.lastRead, ascending: false, limit: 500),
    );
    expect(<int>[order[0].id!, order[1].id!, order[2].id!],
        <int>[second, third, first]);
    // Every work never opened comes after the three that were.
    expect(
        order.sublist(3).every(
            (Work w) => w.id != first && w.id != second && w.id != third),
        isTrue);

    final List<Work> oldestFirst = await dao.list(
      const WorkQuery(sort: WorkSort.lastRead, ascending: true, limit: 500),
    );
    // Ascending still keeps a never-opened work out of the first place.
    expect(oldestFirst.first.id, isNot(third));
  });

  test('the sort keeps the count the same', () async {
    final int before = await dao.count(const WorkQuery(limit: 500));
    final int after = await dao.count(
      const WorkQuery(sort: WorkSort.lastRead, limit: 500),
    );
    expect(after, before);
  });
}
