/// The AO3 connection panel: what is blocked, when it retries, and the two
/// buttons. A test never asks AO3.
library;

import 'dart:convert';

import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/ao3_check_overlay.dart';
import 'package:fic_tracker/ui/settings/ao3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

/// A browser that gives one normal page, and counts what it was asked.
class _FakeBrowser implements Ao3BrowserChannel {
  int started = 0;

  @override
  Future<String?> runScript(String script) async {
    // The start script also names the result, so only the poll is counted.
    if (!script.contains('JSON.stringify')) {
      return 'started';
    }
    started++;
    return jsonEncode(<String, Object?>{
      'status': 200,
      'url': 'https://archiveofourown.org/users/me/bookmarks?page=1',
      'retryAfter': null,
      'body': base64.encode(utf8.encode(
        '<html><body><a href="/users/logout">Log Out</a></body></html>',
      )),
    });
  }

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() async => true;

  @override
  Future<void> clearCookies() async {}
}

class _FakeCheckBrowser extends Ao3CheckBrowser {
  bool shown = false;

  @override
  bool get supported => true;

  @override
  bool get showsPage => true;

  @override
  Future<bool> show() async {
    shown = true;
    return true;
  }

  @override
  void hide() {
    shown = false;
  }
}

class _SignedIn implements SessionStore {
  @override
  Future<Ao3Session?> load() async => Ao3Session(
        cookie: 'test-cookie',
        username: 'sample_reader',
        savedAt: DateTime(2026),
        lastCheckedAt: DateTime(2026),
      );

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;
  late _FakeBrowser browser;
  late WebViewPageSource source;
  late SyncService service;

  setUp(() async {
    // No separate database isolate: a widget test would wait forever for it.
    library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    browser = _FakeBrowser();
  });

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  void makeSource({int maxRequests = 200}) {
    source = WebViewPageSource(
      channel: browser,
      pollInterval: Duration.zero,
      gate: RequestGate(
        minimumGap: Duration.zero,
        maxRequests: maxRequests,
        sleep: (Duration _) async {},
      ),
    );
    service = SyncService(
      source: source,
      sessionStore: _SignedIn(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
  }

  Widget app(Widget home) => testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        syncService: service,
        home: home,
      );

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(Ao3Screen(sessionStore: _SignedIn())));
    await settleAsync(tester, rounds: 40);
  }

  test('a blocked queue stops a sync before any request', () async {
    makeSource();
    source.gate.recordBlock(
      reason: 'AO3 asked for a browser check',
      askedWait: const Duration(hours: 1),
    );

    final outcome = await service.syncNow();

    expect(outcome.error, contains('wait until'));
    expect(browser.started, 0,
        reason: 'a sync must not hold the app for hours');
  });

  testWidgets('a block says why and when, and Try now ends the wait',
      (WidgetTester tester) async {
    makeSource();
    source.gate.recordBlock(
      reason: 'AO3 asked for a browser check',
      askedWait: const Duration(hours: 1),
    );
    await open(tester);

    expect(find.byKey(const ValueKey<String>('ao3-connection-card')),
        findsOneWidget);
    expect(
      find.textContaining('AO3 is asking the app to wait'),
      findsOneWidget,
    );
    expect(find.textContaining('It will try again at'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ao3-try-now')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ao3-try-now')));
    await tester.pump();
    expect(source.gate.isBlocked, isFalse);
    expect(
      find.text('AO3 is not blocking the app right now.'),
      findsOneWidget,
    );
  });

  testWidgets('Open AO3 shows the built-in browser for the check',
      (WidgetTester tester) async {
    makeSource();
    final _FakeCheckBrowser check = _FakeCheckBrowser();
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(Ao3Check.close);
    await tester.pumpWidget(app(Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(child: Ao3Screen(sessionStore: _SignedIn())),
        Ao3CheckBar(browser: check),
      ],
    )));
    await settleAsync(tester, rounds: 40);

    await tester.tap(find.byKey(const ValueKey<String>('ao3-open-browser')));
    await settleAsync(tester, rounds: 20);
    await tester.pump(const Duration(seconds: 2));
    await settleAsync(tester, rounds: 5);

    expect(find.text('Finish the AO3 check'), findsOneWidget);
    expect(check.shown, isTrue);
    expect(
        find.byKey(const ValueKey<String>('ao3-check-bar')), findsOneWidget);
  });

  testWidgets('the check button makes exactly one request',
      (WidgetTester tester) async {
    makeSource();
    await open(tester);

    await tester
        .tap(find.byKey(const ValueKey<String>('ao3-check-connection')));
    await settleAsync(tester, rounds: 10);

    expect(browser.started, 1);
    expect(source.gate.requestsThisSession, 1);
  });

  testWidgets('a full session limit is shown and the check is off',
      (WidgetTester tester) async {
    makeSource(maxRequests: 1);
    // One request uses the only request this session may make.
    await source.gate.run<void>(() async {});
    expect(source.gate.limitReached, isTrue);

    await open(tester);

    expect(
      find.text('This session reached its AO3 request limit.'),
      findsOneWidget,
    );
    final FilledButton button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('ao3-check-connection')),
    );
    expect(button.onPressed, isNull);
  });
}
