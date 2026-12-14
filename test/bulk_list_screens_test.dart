/// Ticking fics on the TBR list, in search results and by a mouse drag.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/library/pick_hide.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/org/organize_screen.dart';
import 'package:fic_tracker/ui/search/search_screen.dart';
import 'package:fic_tracker/ui/tbr/tbr_screen.dart';
import 'package:flutter/gestures.dart';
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
    tempDir = await Directory.systemTemp.createTemp('fic_bulk_screens_');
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
      title: 'Waiting one',
      readingStatus: ReadingStatus.toBeRead,
      priority: Priority.high,
      authors: <Author>[Author(name: 'tester')],
    ));
    await workDao.insert(const Work(
      title: 'Waiting two',
      readingStatus: ReadingStatus.toBeRead,
      priority: Priority.high,
      authors: <Author>[Author(name: 'tester')],
    ));
    await workDao.insert(const Work(
      title: 'The Dragon of the North',
      readingStatus: ReadingStatus.unread,
      authors: <Author>[Author(name: 'tester')],
      notes: 'A quiet story about tea.',
    ));
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildApp(Widget home) {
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
        home: home,
      ),
    );
  }

  /// Lets real database work finish under the test clock.
  ///
  /// With [until], it stops as soon as that is found: a busy machine gets more
  /// rounds instead of a fixed number.
  Future<void> pumpWork(
    WidgetTester tester, {
    int rounds = 40,
    bool Function()? until,
  }) async {
    for (int i = 0; i < rounds; i++) {
      if (until != null && until()) {
        return;
      }
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  testWidgets('a long press on the TBR list ticks the fic and shows the bar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildApp(const TbrScreen()));
    await pumpWork(tester);

    expect(find.text('Waiting one'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bulk2-count')), findsNothing);

    await tester.longPress(find.text('Waiting one'));
    await pumpWork(tester, rounds: 8);

    expect(find.text('1 fic selected'), findsOneWidget);
    final Text count =
        tester.widget<Text>(find.byKey(const ValueKey<String>('bulk2-count')));
    expect(count.data, '1 fic selected');
  });

  testWidgets('a drag with the mouse ticks every TBR fic it passes over',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildApp(const TbrScreen()));
    await pumpWork(tester);

    final Offset start = tester.getCenter(find.text('Waiting one'));
    final TestGesture gesture =
        await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 20));
    // The first move ticks the fic where the drag began, and the bar for the
    // selection pushes the list down, as it does for a plain tick.
    await gesture.moveTo(start + const Offset(0, 14));
    await pumpWork(tester, rounds: 6);
    expect(find.text('1 fic selected'), findsOneWidget);
    final Offset end = tester.getCenter(find.text('Waiting two'));
    await gesture.moveTo(end);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await pumpWork(tester, rounds: 8);

    expect(find.text('2 fics selected'), findsOneWidget);
  });

  testWidgets('the bar can hide the ticked fics from the random pick',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildApp(const TbrScreen()));
    await pumpWork(tester);

    await tester.longPress(find.text('Waiting one'));
    await pumpWork(tester, rounds: 8);
    expect(find.text('1 fic selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bulk2-actions')));
    await pumpWork(tester, rounds: 10);
    // The sheet is longer than the screen, so scroll to the copies group.
    for (int i = 0; i < 3; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -260));
      await pumpWork(tester, rounds: 3);
    }
    expect(
      find.byKey(const ValueKey<String>('bulk2-action-picks')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('bulk2-action-picks')));
    await pumpWork(tester, rounds: 10);
    await tester.tap(find.text('Hide from the random pick'));
    await pumpWork(
      tester,
      rounds: 120,
      until: () => find.text('Done').evaluate().isNotEmpty,
    );

    final Set<int> hidden = (await tester.runAsync(
      () => PickHideStore(settings).ids(),
    ))!;
    expect(hidden.length, 1);
    expect(find.text('Done'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bulk2-result-undo')),
        findsOneWidget);

    // The list reloads after the action. Let that query finish before the
    // database closes, or a busy machine fails the test on database_closed.
    await pumpWork(tester, rounds: 60);
  });

  testWidgets('a shelf can tick its fics and show the bar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final List<Work> works = (await tester.runAsync(() => workDao.all()))!;
    final Work waiting = works.firstWhere((Work w) => w.title == 'Waiting one');
    await tester.runAsync(() async {
      final OrgStore store = OrgStore(database, workDao);
      final int shelfId = await store.createShelf('Winter reads');
      await store.addToShelf(shelfId, waiting.id!);
    });

    await tester.pumpWidget(buildApp(const OrganizeScreen()));
    await pumpWork(tester);

    await tester.tap(find.text('Winter reads'));
    await pumpWork(tester);
    expect(find.text('Waiting one'), findsOneWidget);

    await tester.longPress(find.text('Waiting one'));
    await pumpWork(tester, rounds: 8);

    expect(find.text('1 fic selected'), findsOneWidget);
  });

  testWidgets('a long press in search results ticks the fic it belongs to',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(buildApp(const SearchScreen()));
    await pumpWork(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('search-everything-field')),
      'Dragon',
    );
    await pumpWork(tester);

    expect(find.byKey(const ValueKey<String>('bulk2-count')), findsNothing);
    await tester.longPress(find.text('The Dragon of the North').first);
    await pumpWork(tester, rounds: 8);

    expect(find.text('1 fic selected'), findsOneWidget);
  });
}
