/// Stage 8: every side rail state and every Sync button state, with made-up
/// data and a fake AO3 reader. No network.
library;

import 'dart:async';
import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_queue_source.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/shell/shell_state.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/shell/app_shell.dart';
import 'package:fic_tracker/ui/shell/sync_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'sync_test.dart' show FakeSessionStore, standardPages;
import 'test_support.dart';

class _QueueSource implements Ao3QueueSource {
  _QueueSource(this.pages, {RequestGate? gate})
      : gate = gate ?? RequestGate(minimumGap: Duration.zero);

  final Map<String, String> pages;
  @override
  final RequestGate gate;
  final List<Uri> requested = <Uri>[];
  Completer<void>? testGate;

  @override
  Future<String> page(Uri uri) async {
    requested.add(uri);
    final Completer<void>? wait = testGate;
    if (wait != null) {
      await wait.future;
    }
    final String? html = pages[uri.toString()];
    if (html == null) {
      throw Ao3NotFound(uri.toString());
    }
    return html;
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    requested.add(uri);
    return pages[uri.toString()];
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    requested.add(uri);
    throw const Ao3NetworkError('This fake page source has no files.');
  }

  @override
  void clearCache() {}
}

Future<void> _waitFor(WidgetTester tester, bool Function() check,
    {int rounds = 500}) async {
  for (int i = 0; i < rounds; i++) {
    if (check()) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  fail('The expected state did not arrive.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late TestDownloads parts;
  late BackupService backups;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  Future<void> openLibrary() async {
    library = await TestLibrary.open();
    backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    themes = ThemeController(library.settings);
    await themes.load();
    parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );
    revision = ValueNotifier<int>(0);
  }

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  SyncService serviceFor(
    _QueueSource source,
    FakeSessionStore session,
  ) =>
      SyncService(
        source: source,
        sessionStore: session,
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
        retryDelays: const <Duration>[Duration.zero],
      );

  Widget harness(
    Widget home, {
    SyncService? service,
    FakeSessionStore? session,
  }) =>
      AppScope(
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

  testWidgets('the Sync button has a clear state for off, signed out and ready',
      (WidgetTester tester) async {
    await tester.runAsync(openLibrary);

    await tester.pumpWidget(harness(const Scaffold(body: SyncButton())));
    await settleAsync(tester, rounds: 30);
    expect(find.text('Sync is off in this build'), findsWidgets);

    final _QueueSource source = _QueueSource(standardPages());
    final FakeSessionStore signedOut = FakeSessionStore();
    final SyncService signedOutService = serviceFor(source, signedOut);
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton()),
        service: signedOutService, session: signedOut));
    await _waitFor(
        tester, () => find.text('Sign in to sync').evaluate().isNotEmpty);
    expect(find.text('Sign in to sync with AO3'), findsOneWidget);

    final FakeSessionStore signedIn = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    final SyncService readyService = serviceFor(source, signedIn);
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton()),
        service: readyService, session: signedIn));
    await _waitFor(
        tester, () => find.text('Not synced yet').evaluate().isNotEmpty);
    expect(find.text('Sync'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Sync button says when AO3 needs a check or attention',
      (WidgetTester tester) async {
    await tester.runAsync(openLibrary);
    final RequestGate gate = RequestGate(minimumGap: Duration.zero);
    final _QueueSource source = _QueueSource(<String, String>{}, gate: gate);
    final FakeSessionStore session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    final SyncService service = serviceFor(source, session);
    gate.restore(
      strikes: 1,
      until: DateTime.now().add(const Duration(minutes: 15)),
      reason: 'challenge',
    );

    await tester.pumpWidget(harness(const Scaffold(body: SyncButton()),
        service: service, session: session));
    await _waitFor(
        tester, () => find.text('Complete AO3 check').evaluate().isNotEmpty);
    expect(find.text('Complete AO3 check'), findsWidgets);

    gate.restore(
      strikes: 2,
      until: DateTime.now().add(const Duration(minutes: 15)),
      reason: 'rateLimit',
    );
    // A status reload happens when the button is shown again.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(harness(const Scaffold(body: SyncButton()),
        service: service, session: session));
    await _waitFor(
        tester, () => find.text('Needs attention').evaluate().isNotEmpty);
    expect(find.text('Needs attention'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running sync can pause, resume and cancel from its panel',
      (WidgetTester tester) async {
    await tester.runAsync(openLibrary);
    final _QueueSource source = _QueueSource(standardPages());
    final FakeSessionStore session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    final SyncService service = serviceFor(source, session);
    source.testGate = Completer<void>();

    await tester.pumpWidget(harness(const Scaffold(body: SyncButton()),
        service: service, session: session));
    await settleAsync(tester, rounds: 30);
    unawaited(service.importAll());
    await _waitFor(
        tester, () => service.isRunning && source.requested.isNotEmpty);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Syncing…'), findsWidgets);

    await tester
        .tap(find.byKey(const ValueKey<String>('sync-button-main')).first);
    await settleAsync(tester, rounds: 30);
    expect(find.byKey(const ValueKey<String>('sync-pause')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('sync-cancel')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('sync-pause')));
    await _waitFor(tester, () => service.isPaused);
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Resume'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('sync-cancel')));
    await tester.pump();
    source.testGate!.complete();
    await _waitFor(tester, () => !service.isRunning);
    await tester.pumpWidget(const SizedBox());
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the compact Sync button keeps its name for screen readers',
      (tester) async {
    await tester.runAsync(openLibrary);
    final _QueueSource source = _QueueSource(standardPages());
    final FakeSessionStore session = FakeSessionStore();
    final SyncService service = serviceFor(source, session);
    await tester.pumpWidget(harness(
      const Scaffold(body: Center(child: SyncButton(compact: true))),
      service: service,
      session: session,
    ));
    await _waitFor(tester, () => find.byType(SyncButton).evaluate().isNotEmpty);
    await settleAsync(tester, rounds: 40);
    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final SemanticsNode node = tester
          .getSemantics(find.byKey(const ValueKey<String>('sync-button-main')));
      expect(node.label, 'Sign in to sync');
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
    } finally {
      handle.dispose();
    }
    expect(
        find.byKey(const ValueKey<String>('sync-button-menu')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the side rail remembers width, collapses and opens on a phone',
      (tester) async {
    await tester.runAsync(openLibrary);
    await tester.runAsync(() => ShellStateStore(library.settings)
        .save(ShellState().copyWith(tourDone: true)));

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness(const Scaffold(body: AppShell())));
    await _waitFor(
        tester,
        () => find
            .byKey(const ValueKey<String>('app-rail'))
            .evaluate()
            .isNotEmpty);
    await settleAsync(tester, rounds: 60);

    final Finder rail = find.byKey(const ValueKey<String>('app-rail'));
    expect(tester.getSize(rail).width, 248);
    expect(find.byKey(const ValueKey<String>('rail-section-home')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rail-page-settings')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('rail-page-help')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('shell-back')), findsNothing);

    // A page opened from the rail has a Back button that returns to Home.
    final Finder settings =
        find.byKey(const ValueKey<String>('rail-page-settings'));
    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await _waitFor(
        tester,
        () => find
            .byKey(const ValueKey<String>('quick-demo'))
            .evaluate()
            .isNotEmpty);
    expect(find.byKey(const ValueKey<String>('shell-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('shell-back')));
    await _waitFor(
        tester,
        () => find
            .byKey(const ValueKey<String>('quick-demo'))
            .evaluate()
            .isEmpty);
    expect(find.byKey(const ValueKey<String>('shell-back')), findsNothing);
    expect(find.byKey(const ValueKey<String>('rail-section-home')),
        findsOneWidget);
    await settleAsync(tester, rounds: 40);

    // Drag the edge to make the rail wider, and the width is saved.
    await tester.drag(find.byKey(const ValueKey<String>('rail-resize-handle')),
        const Offset(50, 0));
    await settleAsync(tester, rounds: 40);
    expect(tester.getSize(rail).width, greaterThan(260));
    final ShellState widened = (await tester
        .runAsync(() => ShellStateStore(library.settings).load()))!;
    expect(widened.railWidth, greaterThan(260));

    // Collapse to icons, then open again.
    await tester.tap(find.byKey(const ValueKey<String>('rail-toggle')));
    await settleAsync(tester, rounds: 40);
    expect(tester.getSize(rail).width, 72);
    final ShellState folded = (await tester
        .runAsync(() => ShellStateStore(library.settings).load()))!;
    expect(folded.railExpanded, isFalse);
    await tester.tap(find.byKey(const ValueKey<String>('rail-toggle')));
    await settleAsync(tester, rounds: 40);
    expect(
      (await tester.runAsync(() => ShellStateStore(library.settings).load()))!
          .railExpanded,
      isTrue,
    );

    // A phone uses the bottom bar and the More sheet with its own Sync button.
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(harness(const Scaffold(body: AppShell())));
    await _waitFor(
        tester, () => find.byType(NavigationBar).evaluate().isNotEmpty);
    await settleAsync(tester, rounds: 60);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('app-rail')), findsNothing);
    expect(find.byKey(const ValueKey<String>('shell-back')), findsNothing);

    // The Library tab has a Back button that returns to Home.
    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('All fics'),
    ));
    await _waitFor(
        tester,
        () => find
            .byKey(const ValueKey<String>('shell-back'))
            .evaluate()
            .isNotEmpty);
    await tester.tap(find.byKey(const ValueKey<String>('shell-back')));
    await _waitFor(
        tester,
        () => find
            .byKey(const ValueKey<String>('shell-back'))
            .evaluate()
            .isEmpty);
    await settleAsync(tester, rounds: 40);
    await tester.tap(find.text('More options'));
    await settleAsync(tester, rounds: 40);
    expect(find.byKey(const ValueKey<String>('more-list')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('more-page-home')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('sync-button-main')), findsWidgets);
    await tester.drag(find.byKey(const ValueKey<String>('more-list')),
        const Offset(0, -1500));
    await settleAsync(tester, rounds: 40);
    expect(find.byKey(const ValueKey<String>('more-page-settings')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('more-close')));
    await settleAsync(tester, rounds: 30);
    await tester.pumpWidget(const SizedBox());
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
