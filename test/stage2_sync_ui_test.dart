/// Stage 2 screens: Simple and Advanced sync settings, the Connect to AO3
/// guide, the sync report with health and diagnostic save, and the Sync
/// button's Fix it and More options.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_report.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/auth/sign_in_screen.dart';
import 'package:fic_tracker/ui/common/ao3_check_overlay.dart';
import 'package:fic_tracker/ui/settings/sync_settings_screen.dart';
import 'package:fic_tracker/ui/shell/sync_button.dart';
import 'package:fic_tracker/ui/sync/connect_ao3_guide.dart';
import 'package:fic_tracker/ui/sync/sync_report_screen.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'sync_test.dart' show FakeSource, FakeSessionStore, standardPages;
import 'test_support.dart';

/// Waits for a saved value after a tap. On a busy machine a fixed number of
/// rounds can end before the database write finishes.
Future<void> waitForValue(
  WidgetTester tester,
  bool Function() check, {
  int rounds = 400,
}) async {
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

  Future<void> openService(
    Map<String, String> pages, {
    bool signedIn = true,
    bool awaitFix = false,
  }) async {
    library = await TestLibrary.open();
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
    source = FakeSource(pages);
    session = FakeSessionStore(
      session: signedIn
          ? const Ao3Session(cookie: 'session=abc', username: 'tester')
          : null,
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
      awaitFix: awaitFix,
      retryDelays: const <Duration>[Duration.zero, Duration.zero],
    );
  }

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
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
      appVersion: '1.5.0-test',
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

  testWidgets('Simple settings has four controls and saves them',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.runAsync(() => openService(standardPages()));
    await tester.runAsync(service.loadSettings);

    await tester.pumpWidget(harness(const SyncSettingsScreen()));
    await settleAsync(tester);

    expect(
        find.byKey(const ValueKey<String>('simple-auto-sync')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('simple-every')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('simple-downloads')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('simple-wifi')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('adv-weekly-full')), findsNothing);

    // Auto sync off.
    await tester.tap(find.byKey(const ValueKey<String>('simple-auto-sync')));
    await waitForValue(tester, () => !service.settings.background);
    expect(service.settings.background, isFalse);

    // Download choice: new and updated turns both switches on.
    await tester.tap(find.byKey(const ValueKey<String>('simple-downloads')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.text('New and updated').last);
    await waitForValue(
        tester,
        () =>
            parts.downloads.settings.autoDownloadNew &&
            parts.downloads.settings.autoDownloadUpdated);
    // Let the choice sheet finish closing before the next tap.
    await settleAsync(tester, rounds: 40);
    expect(parts.downloads.settings.autoDownloadNew, isTrue);
    expect(parts.downloads.settings.autoDownloadUpdated, isTrue);

    // Only on Wi-Fi sets both the sync and the download setting.
    await tester.tap(find.byKey(const ValueKey<String>('simple-wifi')));
    await waitForValue(tester,
        () => service.settings.wifiOnly && parts.downloads.settings.wifiOnly);
    expect(service.settings.wifiOnly, isTrue);
    expect(parts.downloads.settings.wifiOnly, isTrue);

    // Saved values are kept.
    await tester.runAsync(service.loadSettings);
    expect(service.settings.background, isFalse);
    expect(service.settings.wifiOnly, isTrue);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Advanced settings keeps the old switches and the tools',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages()));
    await tester.runAsync(service.loadSettings);

    await tester.pumpWidget(harness(const SyncSettingsScreen()));
    await settleAsync(tester);
    await tester.tap(
        find.byKey(const ValueKey<String>('sync-settings-advanced-toggle')));
    await settleAsync(tester, rounds: 20);

    expect(
        find.byKey(const ValueKey<String>('adv-sync-on-open')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('adv-every')), findsOneWidget);

    final Finder weekly = find.byKey(const ValueKey<String>('adv-weekly-full'));
    await tester.scrollUntilVisible(weekly, 200,
        scrollable: find.byType(Scrollable).first);
    expect(weekly, findsOneWidget);
    await tester.tap(weekly);
    await settleAsync(tester, rounds: 30);
    expect(service.settings.weeklyFull, isFalse);

    for (final String key in <String>[
      'sync-more-import-all',
      'sync-more-full',
      'sync-more-gone',
      'sync-more-page-import',
      'sync-more-saved-pages',
      'sync-more-report',
      'sync-more-authors-now',
      'sync-more-sample',
      'sync-more-backups',
    ]) {
      await tester.scrollUntilVisible(find.byKey(ValueKey<String>(key)), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the guide signs in, finds the name, and returns the choice',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages(), signedIn: false));
    ConnectGuideResult? result;
    await tester.pumpWidget(harness(Builder(
      builder: (BuildContext context) => Scaffold(
        body: Center(
          child: FilledButton(
            key: const ValueKey<String>('open-guide'),
            onPressed: () async {
              final ConnectGuideResult? picked =
                  await Navigator.of(context).push<ConnectGuideResult>(
                MaterialPageRoute<ConnectGuideResult>(
                  builder: (BuildContext _) => ConnectAo3Guide(
                    signInOverride: (BuildContext _) async {
                      const Ao3Session saved = Ao3Session(
                        cookie: 'session=abc',
                        username: 'tester',
                      );
                      await session.save(saved);
                      return const Ao3SignInResult.signedIn(saved);
                    },
                  ),
                ),
              );
              result = picked;
            },
            child: const Text('Open guide'),
          ),
        ),
      ),
    )));
    await tester.tap(find.byKey(const ValueKey<String>('open-guide')));
    await settleAsync(tester, rounds: 50);

    expect(find.byKey(const ValueKey<String>('guide-sign-in')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('guide-sign-in')));
    await settleAsync(tester, rounds: 60);

    final TextField nameField = tester.widget<TextField>(
        find.byKey(const ValueKey<String>('guide-username')));
    expect(nameField.controller!.text, 'tester');
    expect(source.requested, isEmpty,
        reason: 'the name found on the sign-in page needs no extra request');

    await tester
        .tap(find.byKey(const ValueKey<String>('guide-username-continue')));
    await settleAsync(tester, rounds: 30);
    expect(find.byKey(const ValueKey<String>('guide-choice-everything')),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('guide-choice-bookmarks')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('guide-start-sync')));
    await settleAsync(tester, rounds: 30);

    expect(result, isNotNull);
    expect(result!.everything, isFalse);
  });

  testWidgets('the guide asks for a name when none was found and checks it',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages()));
    await tester.runAsync(() async {
      await session.save(const Ao3Session(cookie: 'session=abc'));
    });
    await tester.pumpWidget(harness(const ConnectAo3Guide()));
    await settleAsync(tester, rounds: 60);

    final Finder field = find.byKey(const ValueKey<String>('guide-username'));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'tester');
    await tester
        .tap(find.byKey(const ValueKey<String>('guide-username-continue')));
    await settleAsync(tester, rounds: 80);

    expect(
      source.requested.any((Uri u) => u.path.contains('/bookmarks')),
      isTrue,
    );
    expect(find.byKey(const ValueKey<String>('guide-choice-everything')),
        findsOneWidget);
    expect((await tester.runAsync(session.load))!.username, 'tester');
  });

  testWidgets('report shows per-fic changes, filters, health and diagnostic',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages()));
    final List<int> ids = (await tester.runAsync(() async {
      final int first = await library.workDao.insert(const Work(
        ao3Id: '101',
        title: 'First Fic',
        wordCount: 1000,
        chaptersPosted: 2,
        chaptersTotal: 5,
        workStatus: WorkStatus.wip,
        readingStatus: ReadingStatus.reading,
      ));
      final int second = await library.workDao.insert(const Work(
        ao3Id: '102',
        title: 'Second Fic',
        wordCount: 2000,
        chaptersPosted: 1,
        chaptersTotal: 1,
        workStatus: WorkStatus.finished,
        readingStatus: ReadingStatus.read,
      ));
      final SyncReportStore store = SyncReportStore(library.settings);
      await store.add(SyncReport(
        kind: SyncKind.importAll,
        startedAt: DateTime(2026, 2, 20, 10, 0),
        finishedAt: DateTime(2026, 2, 20, 10, 30),
        worksSeen: 3,
        pagesRead: 2,
        changes: const <SyncFicChange>[],
        health: const SyncHealthReport(totalFound: 3),
      ));
      await store.add(SyncReport(
        kind: SyncKind.routine,
        startedAt: DateTime(2026, 3, 1, 9, 0),
        finishedAt: DateTime(2026, 3, 1, 9, 4),
        worksSeen: 5,
        worksNew: 1,
        worksChanged: 2,
        pagesRead: 1,
        changes: <SyncFicChange>[
          SyncFicChange(
            workId: first,
            ao3Id: '101',
            title: 'First Fic',
            types: <SyncChangeType>{SyncChangeType.newChapter},
            details: <String>['Chapter 2 (was 1)'],
          ),
          SyncFicChange(
            workId: second,
            ao3Id: '102',
            title: 'Second Fic',
            types: <SyncChangeType>{SyncChangeType.summary},
            details: <String>['Summary changed'],
          ),
        ],
        health: const SyncHealthReport(
          pages: <SyncHealthPage>[
            SyncHealthPage(page: 1, found: 5, withTags: 2),
            SyncHealthPage(
              page: 2,
              found: 0,
              withTags: 0,
              unreadable: true,
              note: 'empty page with bookmarks expected',
            ),
          ],
          ao3Count: 4,
          totalFound: 5,
          totalWithTags: 2,
          wholeList: true,
          problems: <String>['Bookmark page 2: empty page.'],
        ),
      ));
      return <int>[first, second];
    }))!;
    expect(ids.length, 2);

    await tester.pumpWidget(harness(const SyncReportScreen()));
    await settleAsync(tester, rounds: 80);

    expect(
        find.byKey(const ValueKey<String>('report-heading')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('report-history')), findsOneWidget);
    expect(find.text('First Fic'), findsOneWidget);
    expect(find.text('Second Fic'), findsOneWidget);

    // Filter to new chapters only.
    await tester
        .tap(find.byKey(const ValueKey<String>('report-filter-newChapter')));
    await settleAsync(tester, rounds: 20);
    expect(find.text('First Fic'), findsOneWidget);
    expect(find.text('Second Fic'), findsNothing);

    // The health report is further down the page.
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('report-health')), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey<String>('report-health-mismatch')),
        findsOneWidget);
    expect(find.textContaining('Bookmarks found: 5'), findsOneWidget);

    // Save the diagnostic page on the device. It holds no AO3 user name.
    final Finder save =
        find.byKey(const ValueKey<String>('report-save-diagnostic'));
    await tester.scrollUntilVisible(save, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(save);
    await settleAsync(tester, rounds: 80);
    final Directory folder =
        Directory(p.join(library.directory.path, 'diagnostics'));
    final List<File> files = folder
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.txt'))
        .toList();
    expect(files, isNotEmpty);
    final String text = files.first.readAsStringSync();
    expect(text, contains('Bookmarks found: 5'));
    expect(text, contains('AO3 bookmark count: 4'));
    expect(text, isNot(contains('tester')));

    // Open Library filtered to the changed fics.
    final Finder open =
        find.byKey(const ValueKey<String>('report-open-library'));
    await tester.scrollUntilVisible(open, -250,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(open);
    await settleAsync(tester, rounds: 120);
    expect(find.text('Changed fics'), findsWidgets);
    expect(find.text('First Fic'), findsWidgets);
    expect(find.text('Second Fic'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Sync button shows Fix it, continues, and keeps More options out of the panel',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages(), awaitFix: true));
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton())));
    await settleAsync(tester, rounds: 60);

    source.failWith = const Ao3Challenge();
    await tester.tap(find.byKey(const ValueKey<String>('sync-button-main')));
    for (int i = 0; i < 100 && !service.needsFix; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(service.needsFix, isTrue);
    expect(service.isRunning, isTrue);

    // Open the panel: the progress panel has Fix it and More options, and no
    // old quick/full/settings row.
    await tester.tap(find.byKey(const ValueKey<String>('sync-button-main')));
    await settleAsync(tester, rounds: 40);
    expect(find.byKey(const ValueKey<String>('sync-fix-it')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('sync-panel-more')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('sync-panel-quick')), findsNothing);
    expect(find.byKey(const ValueKey<String>('sync-panel-full')), findsNothing);

    // Fix it lets the run continue by itself. The challenge is cleared first.
    source.failWith = null;
    addTearDown(Ao3Check.close);
    await tester.tap(find.byKey(const ValueKey<String>('sync-fix-it')));
    for (int i = 0; i < 500 && (service.needsFix || service.isRunning); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      // On Windows the check browser opens. Close it, as a person would, so
      // the waiting sync carries on. Other platforms do not open it.
      if (Ao3Check.visible.value) {
        Ao3Check.close();
      }
      await tester.pump();
    }
    expect(service.needsFix, isFalse);
    expect(service.isRunning, isFalse);
    await settleAsync(tester, rounds: 120);
    final List<Work> works =
        (await tester.runAsync(() => library.workDao.list(const WorkQuery())))!;
    expect(works.length, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the menu opens More options and the new Sync settings',
      (WidgetTester tester) async {
    await tester.runAsync(() => openService(standardPages()));
    await tester.runAsync(service.loadSettings);
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton())));
    await settleAsync(tester, rounds: 60);

    await tester.tap(find.byKey(const ValueKey<String>('sync-button-menu')));
    await settleAsync(tester, rounds: 30);
    expect(
        find.byKey(const ValueKey<String>('sync-menu-more')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('sync-menu-more')));
    await settleAsync(tester, rounds: 50);

    expect(
        find.byKey(const ValueKey<String>('more-import-all')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('more-gone-check')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('more-page-import')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('more-saved-pages')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('more-report')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('more-settings')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('more-settings')));
    await settleAsync(tester, rounds: 60);
    expect(find.text('Sync settings'), findsWidgets);
    expect(
        find.byKey(const ValueKey<String>('simple-auto-sync')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
