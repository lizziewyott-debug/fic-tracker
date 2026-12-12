/// Profiles: separate libraries, switching, the PIN, and the screens.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:fic_tracker/startup.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/profiles_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the profile list', () {
    late Directory tempDir;
    late ProfileStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('fic_profiles_test_');
      store = ProfileStore(rootFolder: tempDir.path);
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('the first profile keeps the library file the app already used',
        () async {
      final Profile first = await store.current();

      expect(first.id, ProfileStore.firstId);
      expect(first.isLocked, isFalse);
      expect(store.libraryPath(first.id),
          p.join(tempDir.path, 'fic_tracker.sqlite'));
      expect(File(store.filePath).existsSync(), isTrue);
    });

    test('a new profile gets its own folder and library file', () async {
      final Profile work = await store.create('Work account');

      expect(work.id, 'work-account');
      expect(
          store.libraryPath(work.id),
          p.join(
              tempDir.path, 'profiles', 'work-account', 'fic_tracker.sqlite'));
      expect(Directory(store.folderFor(work.id)).existsSync(), isTrue);
      final List<Profile> all = await store.list();
      expect(
          all.map((Profile profile) => profile.name), contains('Work account'));
    });

    test('a second profile with the same name gets a new id', () async {
      final Profile one = await store.create('Me');
      final Profile two = await store.create('Me');
      expect(one.id, isNot(two.id));
      expect(two.id, 'me-2');
    });

    test('a rename keeps the folder, and a switch is remembered', () async {
      final Profile made = await store.create('Old name');
      await store.rename(made.id, 'New name');
      await store.switchTo(made.id);

      final Profile renamed = (await store.byId(made.id))!;
      expect(renamed.name, 'New name');
      expect((await store.current()).id, made.id);
      expect(store.libraryPath(made.id),
          isNot(store.libraryPath(ProfileStore.firstId)));
    });

    test('a removed profile is moved aside, never deleted', () async {
      final Profile made = await store.create('Gone soon');
      final String folder = store.folderFor(made.id);
      await File(p.join(folder, 'book.epub')).writeAsString('a story');

      await store.remove(made.id);

      expect(await store.byId(made.id), isNull);
      expect(Directory(folder).existsSync(), isFalse);
      final List<Directory> moved = Directory(p.join(tempDir.path, 'profiles'))
          .listSync()
          .whereType<Directory>()
          .where((Directory d) => p.basename(d.path).startsWith('removed-'))
          .toList();
      expect(moved.length, 1);
      expect(File(p.join(moved.first.path, 'book.epub')).existsSync(), isTrue);
    });

    test('the first profile and the last one cannot be removed', () async {
      final Profile first = await store.current();
      await store.remove(first.id);
      expect(await store.byId(first.id), isNotNull);

      final Profile only = await store.create('Only one more');
      await store.remove(ProfileStore.firstId);
      expect(await store.byId(ProfileStore.firstId), isNotNull);
      expect(await store.byId(only.id), isNotNull);
    });

    test('a PIN is asked for, and a wrong one is refused', () async {
      final Profile made = await store.create('Private');

      await store.setPin(made.id, '4821');

      final Profile locked = (await store.byId(made.id))!;
      expect(locked.isLocked, isTrue);
      expect(locked.pinHash, isNot(contains('4821')));
      expect(await store.checkPin(made.id, '4821'), isTrue);
      expect(await store.checkPin(made.id, '4822'), isFalse);

      await store.setPin(made.id, null);
      expect((await store.byId(made.id))!.isLocked, isFalse);
      expect(await store.checkPin(made.id, 'anything'), isTrue);
    });

    test('a broken profile file falls back to the first profile', () async {
      await File(store.filePath).writeAsString('not json');
      final Profile first = await store.current();
      expect(first.id, ProfileStore.firstId);
      expect(await store.list(), hasLength(1));
    });
  });

  group('the profile screens', () {
    late TestLibrary library;
    late ProfileStore store;
    late ThemeController themes;
    late ValueNotifier<int> revision;

    setUp(() async {
      library = await TestLibrary.open();
      store = ProfileStore(rootFolder: library.directory.path);
      themes = ThemeController(library.settings);
      await themes.load();
      revision = ValueNotifier<int>(0);
    });

    tearDown(() async {
      revision.dispose();
      await library.dispose();
    });

    Widget app(Widget home, {List<Profile> profiles = const <Profile>[]}) {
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
        profile: profiles.isEmpty ? null : profiles.first,
        profiles: profiles,
        profileStore: store,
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

    testWidgets('the screen lists the profiles and can make one', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(const ProfilesScreen()));
      // The list comes from the profile file on disk. Wait for the first
      // profile, with real time and a frame at a time, so a slow machine only
      // makes the test later, not failed.
      for (int i = 0;
          i < 120 && find.textContaining('Main').evaluate().isEmpty;
          i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(find.textContaining('Main'), findsWidgets);
      expect(find.text('Make a profile'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('profile-new')));
      await pumpWork(tester, rounds: 6);
      await tester.enterText(
        find.byKey(const ValueKey<String>('profile-name-field')),
        'Second library',
      );
      await tester.tap(find.byKey(const ValueKey<String>('profile-name-save')));
      await pumpWork(tester);

      expect(find.textContaining('Second library'), findsWidgets);
      final List<Profile> all = (await tester.runAsync(store.list))!;
      expect(all.map((Profile profile) => profile.name),
          contains('Second library'));
    });

    testWidgets('a locked profile asks for the PIN and refuses a wrong one', (
      WidgetTester tester,
    ) async {
      final Profile first = (await tester.runAsync(store.current))!;
      await tester.runAsync(() => store.setPin(first.id, '1234'));
      final Profile locked =
          (await tester.runAsync<Profile?>(() => store.byId(first.id)))!;
      expect(locked.isLocked, isTrue);

      await tester.pumpWidget(ProfileGate(
        store: store,
        appVersion: '1.1.0-test',
        first: locked,
      ));
      await pumpWork(tester, rounds: 20);

      expect(find.byKey(const ValueKey<String>('profile-pin-field')),
          findsOneWidget);
      expect(find.textContaining('is locked'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('profile-pin-field')),
        '9999',
      );
      await tester.tap(find.byKey(const ValueKey<String>('profile-unlock')));
      await pumpWork(tester, rounds: 10);

      expect(find.byKey(const ValueKey<String>('profile-pin-problem')),
          findsOneWidget);
    });
  });
}
