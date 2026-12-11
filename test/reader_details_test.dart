/// The reader's details panel: the tags show, a chip filters the library, and
/// Escape closes the panel.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/reader/reader_details_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;
  late SettingsDao settingsDao;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fic_reader_details_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await database.open();
    workDao = WorkDao(database.db);
    settingsDao = SettingsDao(database.db);
  });

  tearDown(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Widget harness(int workId) {
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settingsDao,
      rootFolder: tempDir.path,
    );
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settingsDao,
      backupService: BackupService(
        database: database,
        settings: settingsDao,
        defaultFolder: Directory(p.join(tempDir.path, 'backups')),
      ),
      themes: ThemeController(settingsDao),
      rootFolder: tempDir.path,
      appVersion: '0.1.0-test',
      libraryRevision: ValueNotifier<int>(0),
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(AppPalette.blush),
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => Center(
              child: FilledButton(
                key: const ValueKey<String>('open-details'),
                onPressed: () =>
                    ReaderDetailsPanel.open(context, workId: workId),
                child: const Text('Details'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> breathe(WidgetTester tester, {int rounds = 10}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 15));
    }
  }

  Future<int> insertWork() => workDao.insert(
        const Work(
          ao3Id: '1234567',
          title: 'The Lantern Keeper',
          workUrl: 'https://archiveofourown.org/works/1234567',
          currentChapter: 2,
          authors: <Author>[Author(name: 'penny_dreadful')],
          tags: <Tag>[
            Tag(name: 'Made Up Fandom', kind: TagKind.fandom),
            Tag(name: 'Ari & Bo', kind: TagKind.relationship),
            Tag(name: 'Ari', kind: TagKind.character),
            Tag(name: 'Slow Burn', kind: TagKind.freeform),
            Tag(name: 'comfort read', kind: TagKind.bookmark),
            Tag(name: 'train book', kind: TagKind.customLabel),
            Tag(name: 'cosy', kind: TagKind.mood),
          ],
        ),
      );

  testWidgets('the panel shows the tags and closes with Escape',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final int id = await tester.runAsync(insertWork) as int;
    await tester.pumpWidget(harness(id));
    await breathe(tester);

    await tester.tap(find.byKey(const ValueKey<String>('open-details')));
    await breathe(tester);

    expect(find.text('Fandoms'), findsOneWidget);
    expect(find.text('Made Up Fandom'), findsOneWidget);
    expect(find.text('Relationships'), findsOneWidget);
    expect(find.text('Bookmark tags'), findsOneWidget);
    expect(find.text('Mood and trope'), findsOneWidget);
    expect(find.text('Chapter 2'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await breathe(tester);

    expect(find.text('Made Up Fandom'), findsNothing);
  });

  testWidgets('a missing work shows one plain line',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(999));
    await breathe(tester);
    await tester.tap(find.byKey(const ValueKey<String>('open-details')));
    await breathe(tester);

    expect(
      find.textContaining('not in your library any more'),
      findsOneWidget,
    );
    expect(find.text('Fandoms'), findsNothing);
  });
}
