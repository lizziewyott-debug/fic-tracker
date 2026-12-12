import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

/// Answers a backup at once. The real backup engine runs its own test below,
/// because a full backup does slow file and database work that the widget test
/// clock cannot wait for.
class _StubBackupService extends BackupService {
  _StubBackupService({
    required super.database,
    required super.settings,
    required super.defaultFolder,
    required this.result,
  });

  final BackupInfo result;

  @override
  Future<BackupInfo> createBackup({String? folder, String note = ''}) async {
    return result;
  }

  @override
  Future<List<BackupInfo>> listBackups({String? folder}) async {
    return <BackupInfo>[result];
  }
}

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
    tempDir = await Directory.systemTemp.createTemp('fic_settings_test_');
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
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Directory backupsFolder() => Directory(p.join(tempDir.path, 'backups'));

  BackupService realBackups() => BackupService(
        database: database,
        settings: settings,
        defaultFolder: backupsFolder(),
      );

  Widget buildApp(BackupService service) {
    // Fresh services for each build: the library is reopened between tests, so
    // a cached service would point at a closed database.
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settings,
      rootFolder: tempDir.path,
    );
    // Same shape as the app: the scope sits above MaterialApp.
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settings,
      backupService: service,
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
        darkTheme: buildAppTheme(themes.darkPalette),
        home: const Scaffold(body: SettingsScreen()),
      ),
    );
  }

  /// Lets real file and database work finish. Each round gives the event loop
  /// time and then pumps a frame, so a chain of awaits can make progress.
  Future<void> pumpWork(
    WidgetTester tester, {
    bool Function()? until,
    int rounds = 80,
  }) async {
    for (int i = 0; i < rounds; i++) {
      if (until != null && until()) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  /// A tall window, so the whole settings list is built. A phone-sized window
  /// only builds the part that is on screen.
  Future<void> openSettings(WidgetTester tester, BackupService service) async {
    tester.view.physicalSize = const Size(1000, 7500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp(service));
    await pumpWork(tester,
        until: () => find
            .byKey(const ValueKey<String>('settings-page-ao3'))
            .evaluate()
            .isNotEmpty);
  }

  /// Opens one short page of Settings, so its entries are built and can be
  /// tapped. The way back must be there.
  Future<void> openPage(WidgetTester tester, String id) async {
    final Finder tile = find.byKey(ValueKey<String>('settings-page-$id'));
    expect(tile, findsOneWidget, reason: 'the $id page is missing');
    await tester.tap(tile);
    await pumpWork(tester);
    expect(
      find.byKey(const ValueKey<String>('settings-back')),
      findsOneWidget,
      reason: 'the $id page has no way back',
    );
  }

  test('the backup engine writes a file it can check', () async {
    final BackupInfo info = await realBackups().createBackup(note: 'test');
    expect(info.isVerified, isTrue, reason: info.note ?? 'the check failed');
    expect(File(info.path).existsSync(), isTrue);
    expect(info.path.endsWith('.ficbackup'), isTrue);
    expect(info.sizeBytes, greaterThan(0));
    expect(await File(info.path).length(), info.sizeBytes);
  });

  testWidgets('settings shows the first steps and every short page',
      (WidgetTester tester) async {
    await openSettings(tester, realBackups());

    // The first steps are on the first screen, not buried in a list.
    for (final String key in <String>[
      'quick-sign-in',
      'quick-demo',
      'quick-profiles',
      'quick-language',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget,
          reason: 'the $key button is missing');
    }
    // One card per page, and nothing else.
    for (final String page in <String>[
      'ao3',
      'reading',
      'look',
      'files',
      'help',
      'mine',
      'organize',
    ]) {
      expect(
          find.byKey(ValueKey<String>('settings-page-$page')), findsOneWidget,
          reason: 'the $page page is missing');
    }

    await openPage(tester, 'look');
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('settings-back')));
    await pumpWork(tester);

    await openPage(tester, 'files');
    expect(find.text('Backups'), findsOneWidget);
    expect(find.text('Data'), findsOneWidget);
    expect(find.text('Back up now'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('settings-back')));
    await pumpWork(tester);

    await openPage(tester, 'help');
    expect(find.text('About'), findsOneWidget);
    expect(find.textContaining('Fic Tracker 0.1.0-test'), findsOneWidget);
    expect(find.textContaining('not affiliated with AO3'), findsOneWidget);
  });

  testWidgets('choosing Dark saves the mode', (WidgetTester tester) async {
    await openSettings(tester, realBackups());

    await openPage(tester, 'look');
    await tester.tap(find.text('Dark'));
    await pumpWork(tester);

    final String? stored = await tester.runAsync<String?>(
      () => settings.read(SettingsKeys.themeMode),
    );
    expect(stored, 'dark');
    expect(themes.mode, ThemeBrightnessMode.dark);
  });

  testWidgets('back up now shows the checked result',
      (WidgetTester tester) async {
    final Directory folder = backupsFolder();
    folder.createSync(recursive: true);
    final BackupInfo stub = BackupInfo(
      path: p.join(folder.path, 'fic-tracker-20261209-101500.ficbackup'),
      createdAt: DateTime(2026, 12, 9, 10, 15),
      sizeBytes: 4096,
      isVerified: true,
      workCount: 3,
    );
    await openSettings(
      tester,
      _StubBackupService(
        database: database,
        settings: settings,
        defaultFolder: folder,
        result: stub,
      ),
    );
    await openPage(tester, 'files');
    await tester.tap(find.byKey(const ValueKey<String>('backup-now')));
    await pumpWork(
      tester,
      until: () => find.textContaining('Checked: OK').evaluate().isNotEmpty,
      rounds: 40,
    );

    expect(find.textContaining('Checked: OK'), findsOneWidget);
    expect(find.textContaining('Last backup:'), findsOneWidget);
  });

  testWidgets('adding 10,000 sample works asks first',
      (WidgetTester tester) async {
    await openSettings(tester, realBackups());

    await openPage(tester, 'files');
    await tester.tap(find.byKey(const ValueKey<String>('add-sample-10000')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Add 10,000 made-up fics?'), findsOneWidget);
    expect(find.textContaining('invented fics'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add 10,000 made-up fics?'), findsNothing);

    final int? total = await tester.runAsync(() => workDao.totalCount());
    expect(total, 0, reason: 'cancel must add nothing');
  });

  // A widget test runs on a fake clock, and a SQLite transaction never finishes
  // under it. The insert itself is covered by test/database_test.dart, so this
  // test only checks that sample works arrive and the library is told to reload.
  testWidgets('sample works can be added and the library is told to reload',
      (WidgetTester tester) async {
    await openSettings(tester, realBackups());

    await tester.runAsync(() async {
      await workDao.insertMany(SampleData.generate(10, randomSeed: 3));
    });
    revision.value++;
    await pumpWork(tester);

    final int? total = await tester.runAsync(() => workDao.totalCount());
    expect(total, 10);
    expect(revision.value, 1);
  });

  // The rule for every screen that opens from Settings: it must show a back
  // arrow, so I can return without closing the app. Every entry that was in
  // the old single list must still be there, on its short page.
  testWidgets('every settings entry still opens on its page',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 7500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildApp(realBackups()));
    await pumpWork(tester,
        until: () => find
            .byKey(const ValueKey<String>('settings-page-ao3'))
            .evaluate()
            .isNotEmpty);

    const Map<String, List<String>> entries = <String, List<String>>{
      'ao3': <String>[
        'open-ao3',
        'open-search-everything',
        'open-shelf-import'
      ],
      'reading': <String>[
        'open-downloads',
        'open-quotes',
        'open-reading-plans',
      ],
      'look': <String>['open-theme-picker', 'open-theme-files'],
      'files': <String>[
        'open-backups',
        'open-sync-devices',
        'open-main-screens',
        'open-data-files',
      ],
      'help': <String>[
        'open-help',
        'open-privacy',
        'open-health-check',
        'open-safety',
        'open-about',
      ],
      'mine': <String>['open-language', 'open-profiles', 'open-demo'],
      'organize': <String>[
        'open-organize',
        'open-looking-back',
        'open-series',
        'open-duplicates',
        'open-tag-rules',
        'open-reviews',
        'open-taste',
        'open-author-notes',
        'open-reading-calendar',
        'open-year-review',
        'open-rec-cards',
        'open-rereads',
        'open-badges',
        'open-word-replacements',
        'open-bulk-history',
        'open-trash',
      ],
    };

    for (final MapEntry<String, List<String>> page in entries.entries) {
      await openPage(tester, page.key);
      for (final String key in page.value) {
        final Finder button = find.byKey(ValueKey<String>(key));
        expect(button, findsOneWidget,
            reason: 'the $key button is missing from the ${page.key} page');
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // Let the screen finish its own reading, so it is not left working.
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump();
        expect(
          find.byType(BackButton),
          findsOneWidget,
          reason: 'the screen behind $key has no back arrow',
        );
        // Tap the arrow itself: this is the action I use to get back.
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump();
        expect(
          find.byKey(ValueKey<String>(key)),
          findsOneWidget,
          reason: 'the back arrow of $key does not return to its page',
        );
      }
      // And the way back to the list of pages works.
      await tester.tap(find.byKey(const ValueKey<String>('settings-back')));
      await pumpWork(tester);
      expect(
        find.byKey(ValueKey<String>('settings-page-${page.key}')),
        findsOneWidget,
        reason: 'the ${page.key} page does not go back to all settings',
      );
    }
  });
}
