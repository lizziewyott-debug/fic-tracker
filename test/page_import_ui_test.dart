/// UI tests for page-limited imports: the Pages per import setting, estimate,
/// progress panel, controls, Sync button, Home attention and the report.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/home/home_snapshot.dart';
import 'package:fic_tracker/core/sync/import_page_math.dart';
import 'package:fic_tracker/core/sync/page_import_position.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/ao3_screen.dart';
import 'package:fic_tracker/ui/settings/sync_settings_screen.dart';
import 'package:fic_tracker/ui/shell/sync_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'sync_test.dart' show FakeSource, FakeSessionStore, standardPages;
import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, bool Function() check,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (check()) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late TestDownloads parts;
  late ThemeController themes;
  late BackupService backups;
  late ValueNotifier<int> revision;
  late FakeSource source;
  late FakeSessionStore session;
  late SyncService service;
  bool opened = false;

  Future<void> openService() async {
    library = await TestLibrary.open();
    opened = true;
    themes = ThemeController(library.settings);
    await themes.load();
    backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );
    revision = ValueNotifier<int>(0);
    source = FakeSource(standardPages());
    session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      retryDelays: const <Duration>[Duration.zero, Duration.zero],
    );
    await service.loadSettings();
  }

  tearDown(() async {
    if (!opened) {
      return;
    }
    revision.dispose();
    await library.dispose();
  });

  Widget harness(Widget home) {
    return AppScope(
      database: library.database,
      workDao: library.workDao,
      settingsDao: library.settings,
      backupService: backups,
      themes: themes,
      rootFolder: library.directory.path,
      appVersion: '1.6.0-test',
      libraryRevision: revision,
      syncService: service,
      ao3SessionStore: session,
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

  test('continue labels follow the setting and the text helpers are plain', () {
    expect(continueImportLabel(pagesPerImport: 10, pagesLeft: 42),
        'Continue import (10 pages)');
    expect(continueImportLabel(pagesPerImport: 10, pagesLeft: 2),
        'Continue import (10 pages)');
    expect(continueImportLabel(pagesPerImport: 1), 'Continue import (1 page)');
    expect(continueImportLabel(pagesPerImport: 0),
        'Continue import (all remaining)');
    expect(pagesPerImportChoiceLabel(0), 'All');
    expect(pagesPerImportChoiceLabel(20), '20');
    expect(importEstimateText(10), contains('10 pages'));
    expect(importEstimateText(10), contains('5s apart'));
    expect(importEstimateText(10), contains('about 50 seconds'));
    expect(
      importProgressText(
        const ImportPosition(
          sourceKey: 'own',
          lastPage: 20,
          totalPages: 62,
          chunkStartPage: 11,
        ),
        libraryCount: 1000,
      ),
      'Pages 11 to 20 of 62 imported. 42 pages left. '
      '1,000 bookmarks in your library.',
    );
    expect(
      importProgressText(
        const ImportPosition(sourceKey: 'own', finished: true, totalPages: 62),
        libraryCount: 1000,
      ),
      startsWith('Import finished'),
    );
  });

  testWidgets('Sync settings keeps Pages per import, custom and the estimate',
      (WidgetTester tester) async {
    await tester.runAsync(openService);
    await tester.pumpWidget(harness(const SyncSettingsScreen()));
    await settleAsync(tester);

    expect(find.text('Pages per import'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('sync-pages-per-import')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('sync-pages-estimate')),
        findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('sync-pages-per-import')));
    await settleAsync(tester, rounds: 20);
    await tester.tap(find.text('10').last);
    await _waitFor(tester, () => service.settings.pagesPerImport == 10);
    expect(service.settings.pagesPerImport, 10);
    await settleAsync(tester, rounds: 30);
    expect(find.textContaining('10 pages'), findsWidgets);
    expect(find.textContaining('about 50 seconds'), findsOneWidget);

    // Custom number.
    await tester
        .tap(find.byKey(const ValueKey<String>('sync-pages-per-import')));
    await settleAsync(tester, rounds: 20);
    await tester.tap(find.text('Custom…').last);
    await settleAsync(tester, rounds: 20);
    await tester.enterText(
        find.byKey(const ValueKey<String>('import-pages-custom-field')), '7');
    await tester
        .tap(find.byKey(const ValueKey<String>('import-pages-custom-save')));
    await _waitFor(tester, () => service.settings.pagesPerImport == 7);
    await settleAsync(tester, rounds: 50);
    expect(service.settings.pagesPerImport, 7);
    expect(find.textContaining('7 (custom)'), findsOneWidget);
  });

  testWidgets('AO3 import screen shows progress, estimate and the controls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.runAsync(openService);
    await tester.runAsync(() async {
      await service.saveSettings(const SyncSettings(pagesPerImport: 1));
      await service.importNextPages();
      await service.saveSettings(const SyncSettings(pagesPerImport: 10));
    });
    await tester.pumpWidget(harness(Ao3Screen(sessionStore: session)));
    await settleAsync(tester, rounds: 120);

    final ImportPosition? loaded = await tester.runAsync<ImportPosition?>(
        () => ImportPositionStore(library.settings).load('own'));
    final ImportPosition pos = loaded!;
    expect(pos.lastPage, 1);
    expect(find.text('Pages per import'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('import-progress-text')),
        findsOneWidget);
    expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey<String>('import-progress-text')))
            .data,
        contains('Pages 1 to 1 of 2 imported.'));
    expect(find.byKey(const ValueKey<String>('import-progress-bar')),
        findsOneWidget);
    expect(find.text('Import next 10 pages'), findsWidgets);
    expect(find.text('Import all remaining'), findsOneWidget);
    expect(find.text('Start over from page 1'), findsOneWidget);
    expect(find.text('Jump to page N'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('import-pages-estimate')),
        findsOneWidget);

    // Jump warns before it runs.
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('import-jump')));
    await tester.tap(find.byKey(const ValueKey<String>('import-jump')));
    await settleAsync(tester, rounds: 20);
    expect(find.textContaining('may skip bookmarks'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settleAsync(tester, rounds: 20);

    // Start over asks first, and says nothing is deleted.
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('import-start-over')));
    await tester.tap(find.byKey(const ValueKey<String>('import-start-over')));
    await settleAsync(tester, rounds: 20);
    expect(find.textContaining('Nothing you already imported is deleted'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settleAsync(tester, rounds: 20);
  });

  testWidgets('the Sync button follows Pages per import while pages remain',
      (WidgetTester tester) async {
    await tester.runAsync(openService);
    await tester.runAsync(() async {
      await service.saveSettings(const SyncSettings(pagesPerImport: 1));
      await service.importNextPages();
      await service.saveSettings(const SyncSettings(pagesPerImport: 10));
    });
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton())));
    await settleAsync(tester, rounds: 120);
    expect(find.text('Continue import (10 pages)'), findsOneWidget);

    await tester.runAsync(
        () => service.saveSettings(const SyncSettings(pagesPerImport: 3)));
    await tester.pump(const Duration(seconds: 3));
    await settleAsync(tester, rounds: 80);
    expect(find.text('Continue import (3 pages)'), findsOneWidget);

    await tester.runAsync(
        () => service.saveSettings(const SyncSettings(pagesPerImport: 0)));
    await tester.pump(const Duration(seconds: 3));
    await settleAsync(tester, rounds: 80);
    expect(find.text('Continue import (all remaining)'), findsOneWidget);
  });

  testWidgets('Home Needs attention follows the same setting',
      (WidgetTester tester) async {
    await tester.runAsync(openService);
    await tester.runAsync(() async {
      await service.saveSettings(const SyncSettings(pagesPerImport: 1));
      await service.importNextPages();
      await service.saveSettings(const SyncSettings(pagesPerImport: 10));
    });
    AppScope? captured;
    await tester.pumpWidget(harness(Builder(builder: (BuildContext context) {
      captured = AppScope.of(context);
      return const SizedBox();
    })));
    await settleAsync(tester, rounds: 20);
    final HomeSnapshot? snap =
        await tester.runAsync(() => HomeSnapshot.load(captured!));
    expect(snap, isNotNull);
    expect(snap!.importPending, isTrue);
    expect(snap.importContinueLabel, 'Continue import (10 pages)');
    final AttentionItem item = snap.attention.firstWhere(
        (AttentionItem a) => a.kind == AttentionKind.continueImport);
    expect(item.label, 'Continue import (10 pages)');
  });
}
