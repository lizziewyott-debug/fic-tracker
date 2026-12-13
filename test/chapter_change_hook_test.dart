/// A second copy of a fic keeps what changed, without touching either file.
library;

import 'dart:io';

import 'package:fic_tracker/core/downloads/chapter_change_store.dart';
import 'package:fic_tracker/core/downloads/chapter_diff.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_fixtures.dart';
import 'test_support.dart';

void main() {
  test('a newer copy stores one changed chapter and keeps both files',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 95).first);
    final Work work = (await library.workDao.all()).first;

    final File first = File('${library.directory.path}/first.epub');
    await first.writeAsBytes(buildEpub(
      chapterBodies: <String>['The lamp was lit.', 'Rain on the roof.'],
    ));
    await parts.downloads.linkFile(work, first.path, copy: true);

    final File second = File('${library.directory.path}/second.epub');
    await second.writeAsBytes(buildEpub(
      chapterBodies: <String>['The lamp was lit.', 'Rain on the roof, louder.'],
    ));
    await parts.downloads.linkFile(work, second.path, copy: true);

    final List<ChapterChange> changes =
        await ChapterChangeStore.fromAppDatabase(library.database)
            .changesOf(id);
    expect(changes.length, 1);
    expect(changes.first.kind, ChapterChangeKind.changed);
    expect(changes.first.index, 1);
    expect(changes.first.newText, contains('louder'));

    final List<String> files = await library.database.db
        .query('downloads',
            columns: <String>['file_path'],
            where: 'work_id = ?',
            whereArgs: <Object?>[id])
        .then((List<Map<String, Object?>> rows) => <String>[
              for (final Map<String, Object?> row in rows)
                '${row['file_path']}',
            ]);
    expect(files.length, 2, reason: 'the older copy is kept');
    for (final String path in files) {
      expect(File(path).existsSync(), isTrue);
    }
  });

  test('a new chapter in a newer copy is added and named', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 96).first);
    final Work work = (await library.workDao.all()).first;

    final File first = File('${library.directory.path}/one.epub');
    await first.writeAsBytes(buildEpub(
      chapterTitles: <String>['One'],
      chapterBodies: <String>['The lamp was lit.'],
    ));
    await parts.downloads.linkFile(work, first.path, copy: true);

    final File second = File('${library.directory.path}/two.epub');
    await second.writeAsBytes(buildEpub(
      chapterTitles: <String>['One', 'Two'],
      chapterBodies: <String>['The lamp was lit.', 'A new ending arrived.'],
    ));
    await parts.downloads.linkFile(work, second.path, copy: true);

    final List<ChapterChange> changes =
        await ChapterChangeStore.fromAppDatabase(library.database)
            .changesOf(id);
    expect(changes.length, 1);
    expect(changes.first.kind, ChapterChangeKind.added);
    expect(changes.first.newTitle, 'Two');
  });
}
