/// Demo mode: a made-up library that never touches my own.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/demo/demo_library.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/demo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the demo library', () {
    late TestLibrary real;

    setUp(() async {
      real = await TestLibrary.open();
    });

    tearDown(() async {
      await real.dispose();
    });

    test('the demo folder sits beside the real library, not in it', () {
      final String root = DemoLibrary.rootFor(real.directory.path);
      expect(root, p.join(real.directory.path, 'demo'));
      expect(p.isWithin(real.directory.path, root), isTrue);
      // The real library file is not inside the demo folder.
      expect(p.isWithin(root, p.join(real.directory.path, 'library.sqlite')),
          isFalse);
    });

    test('a fresh demo folder is empty, and clears an old one', () async {
      final String root = await DemoLibrary.freshRoot(real.directory.path);
      expect(Directory(root).existsSync(), isTrue);
      await File(p.join(root, 'old.txt')).writeAsString('old');

      await DemoLibrary.freshRoot(real.directory.path);

      expect(File(p.join(root, 'old.txt')).existsSync(), isFalse);
    });

    test('it fills the demo library and leaves the real one alone', () async {
      await real.workDao.insert(const Work(
        ao3Id: 'real-1',
        title: 'A real work I must keep',
      ));
      final int realBefore = (await real.workDao.all()).length;

      final String root = await DemoLibrary.freshRoot(real.directory.path);
      final AppDatabase demo = AppDatabase(
        filePath: p.join(root, 'fic_tracker.sqlite'),
      );
      await demo.open();
      addTearDown(demo.close);

      final int made = await DemoLibrary.fill(demo);

      expect(made, DemoLibrary.workCount);
      final List<Work> demoWorks = await WorkDao.fromAppDatabase(demo).all();
      expect(demoWorks.length, DemoLibrary.workCount);
      expect(demoWorks.every((Work work) => work.title.isNotEmpty), isTrue);
      // No demo work is in the real library, and the real work is still there.
      expect((await real.workDao.all()).length, realBefore);
      final List<Work> realWorks = await real.workDao.all();
      expect(realWorks.single.title, 'A real work I must keep');
    });

    test('the demo library is the same every time', () async {
      Future<List<String>> titles() async {
        final String root = await DemoLibrary.freshRoot(real.directory.path);
        final AppDatabase demo =
            AppDatabase(filePath: p.join(root, 'fic_tracker.sqlite'));
        await demo.open();
        await DemoLibrary.fill(demo);
        final List<String> names = <String>[
          for (final Work work in await WorkDao.fromAppDatabase(demo).all())
            work.title,
        ];
        await demo.close();
        return names;
      }

      final List<String> first = await titles();
      final List<String> second = await titles();
      expect(second, first);
    });

    test('the demo library is its own library, not the first profile', () {
      // The app key is built from the profile id, so an id of its own makes the
      // screens rebuild when demo mode starts and ends.
      expect(DemoLibrary.profile().id, 'demo');
      expect(DemoLibrary.profile().id, isNot(ProfileStore.firstId));
      expect(DemoLibrary.profile().name, DemoLibrary.name);
    });

    test('a demo file is never put in the profile list', () async {
      final ProfileStore profiles =
          ProfileStore(rootFolder: real.directory.path);
      await DemoLibrary.freshRoot(real.directory.path);
      DemoLibrary.store(real.directory.path);

      expect((await profiles.list()).map((Profile profile) => profile.id),
          <String>[ProfileStore.firstId]);
    });
  });

  group('the demo screens', () {
    late TestLibrary library;
    late ThemeController themes;
    late ValueNotifier<int> revision;

    setUp(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
      revision = ValueNotifier<int>(0);
    });

    tearDown(() async {
      revision.dispose();
      await library.dispose();
    });

    Widget app(
      Widget home, {
      bool demoMode = false,
      Future<void> Function()? onLeave,
      Future<void> Function()? onEnter,
    }) {
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
      return AppScope(
        database: library.database,
        workDao: library.workDao,
        settingsDao: library.settings,
        backupService: BackupService(
          database: library.database,
          settings: library.settings,
          defaultFolder: Directory(p.join(library.directory.path, 'backups')),
        ),
        themes: themes,
        rootFolder: library.directory.path,
        appVersion: '1.1.0-test',
        libraryRevision: revision,
        demoMode: demoMode,
        onEnterDemo: onEnter,
        onLeaveDemo: onLeave,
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

    testWidgets('the demo switch tells the app to open the demo library', (
      WidgetTester tester,
    ) async {
      int entered = 0;
      int left = 0;
      await tester.pumpWidget(app(
        const DemoModeScreen(),
        demoMode: false,
        onEnter: () async => entered++,
        onLeave: () async => left++,
      ));
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('demo-switch')), findsOneWidget);
      expect(find.textContaining('made-up library'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey<String>('demo-switch')));
      await tester.pumpAndSettle();

      expect(entered, 1);
      expect(left, 0);
    });

    testWidgets('the label shows over the app while demo mode is on', (
      WidgetTester tester,
    ) async {
      int left = 0;
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
      await tester.pumpWidget(FicTrackerApp(
        database: library.database,
        workDao: library.workDao,
        settingsDao: library.settings,
        backupService: BackupService(
          database: library.database,
          settings: library.settings,
          defaultFolder: Directory(p.join(library.directory.path, 'backups')),
        ),
        themes: themes,
        rootFolder: library.directory.path,
        appVersion: '1.1.0-test',
        libraryRevision: revision,
        downloads: parts.downloads,
        downloadQueue: parts.downloadQueue,
        downloadStore: parts.downloadStore,
        readerStore: parts.readerStore,
        demoMode: true,
        onLeaveDemo: () async => left++,
      ));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }

      expect(find.byKey(const ValueKey<String>('demo-banner')), findsOneWidget);
      expect(find.textContaining('DEMO MODE'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('demo-leave')));
      await tester.pump();
      expect(left, 1);
    });
  });
}
