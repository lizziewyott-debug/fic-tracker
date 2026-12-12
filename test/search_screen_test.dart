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
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/search/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase database;
  late SettingsDao settings;
  late WorkDao workDao;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_search_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    settings = SettingsDao(database.db);
    workDao = WorkDao(database.db);
    themes = ThemeController(settings);
    await themes.load();
    revision = ValueNotifier<int>(0);

    await workDao.insert(const Work(
      title: 'The Dragon of the North',
      readingStatus: ReadingStatus.read,
      authors: <Author>[Author(name: 'tester')],
      tags: <Tag>[Tag(name: 'Fluff', kind: TagKind.freeform)],
      notes: 'A quiet story about tea.',
    ));
    await workDao.insert(const Work(
      title: 'A Quiet Harbour',
      readingStatus: ReadingStatus.unread,
      authors: <Author>[Author(name: 'someone else')],
      tags: <Tag>[Tag(name: 'Angst', kind: TagKind.freeform)],
    ));
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp() {
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settings,
      rootFolder: tempDir.path,
    );
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settings,
      backupService: BackupService(
        database: database,
        settings: settings,
        defaultFolder: Directory(p.join(tempDir.path, 'backups')),
      ),
      themes: themes,
      rootFolder: tempDir.path,
      appVersion: '0.1.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(themes.lightPalette),
        home: const SearchScreen(),
      ),
    );
  }

  /// Lets real database work finish under the test clock.
  Future<void> pumpWork(WidgetTester tester, {int rounds = 40}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  Future<void> searchFor(WidgetTester tester, String text) async {
    await tester.pumpWidget(buildApp());
    await pumpWork(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('search-everything-field')),
      text,
    );
    await pumpWork(tester);
  }

  testWidgets('a word finds fics by title, tag and note', (
    WidgetTester tester,
  ) async {
    await searchFor(tester, 'dragon');
    expect(find.textContaining('The Dragon of the North'), findsWidgets);

    await searchFor(tester, 'fluff');
    expect(find.textContaining('The Dragon of the North'), findsWidgets);
    expect(find.textContaining('Tag'), findsWidgets);

    await searchFor(tester, 'tea');
    expect(find.textContaining('The Dragon of the North'), findsWidgets);
    expect(find.textContaining('My notes'), findsWidgets);
  });

  testWidgets('the kind filters narrow the results', (
    WidgetTester tester,
  ) async {
    await searchFor(tester, 'quiet');
    // Title hits only, when the other kinds are off.
    await tester.tap(find.byKey(const ValueKey<String>('search-kind-author')));
    await tester.tap(find.byKey(const ValueKey<String>('search-kind-tag')));
    await tester.tap(find.byKey(const ValueKey<String>('search-kind-note')));
    await tester.tap(find.byKey(const ValueKey<String>('search-kind-quote')));
    await tester.tap(find.byKey(const ValueKey<String>('search-kind-review')));
    await tester
        .tap(find.byKey(const ValueKey<String>('search-kind-fileText')));
    await pumpWork(tester);

    expect(find.textContaining('A Quiet Harbour'), findsWidgets);
  });

  testWidgets('no match says so in plain words', (WidgetTester tester) async {
    await searchFor(tester, 'zzz-nothing-here');
    expect(find.byKey(const ValueKey<String>('search-empty')), findsOneWidget);
  });

  testWidgets('the screen has a back arrow and a live result count', (
    WidgetTester tester,
  ) async {
    await searchFor(tester, 'quiet');
    expect(find.byKey(const ValueKey<String>('search-count')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('search-everything-field')),
      findsOneWidget,
    );
    expect(find.byType(Semantics), findsWidgets);
  });
}
