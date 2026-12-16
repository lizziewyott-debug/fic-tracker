/// The check bar opens the browser, and "Done, try again" makes one request.
///
/// No real browser and no network: the saved challenge and success pages stand
/// in for AO3's answers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/fetch/webview_page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/ao3_check_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

class _FakeCheckBrowser extends Ao3CheckBrowser {
  bool shown = false;

  /// A test that wants an empty area sets this to false.
  bool drew = true;

  @override
  bool get supported => true;

  @override
  bool get showsPage => drew;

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

class _FakeBrowser implements Ao3BrowserChannel {
  Map<String, Object?>? answer;

  @override
  Future<String?> runScript(String script) async {
    if (!script.contains('JSON.stringify')) {
      return 'started';
    }
    final Map<String, Object?>? current = answer;
    return current == null ? null : jsonEncode(current);
  }

  @override
  Future<bool> isReady() async => true;

  @override
  Future<bool> ensureStarted() async => true;

  @override
  Future<void> clearCookies() async {}
}

Map<String, Object?> _answer(String body, {int status = 200}) {
  return <String, Object?>{
    'status': status,
    'url': 'https://archiveofourown.org/users/me/bookmarks',
    'retryAfter': null,
    'body': base64.encode(utf8.encode(body)),
  };
}

class _SignedInSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async =>
      const Ao3Session(cookie: 'session=abc', username: 'tester');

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
  late _FakeBrowser channel;
  late WebViewPageSource source;
  late SyncService service;

  setUp(() async {
    library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    channel = _FakeBrowser();
    source = WebViewPageSource(
      channel: channel,
      pollInterval: Duration.zero,
      gate: RequestGate(minimumGap: Duration.zero),
    );
    service = SyncService(
      source: source,
      sessionStore: _SignedInSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
  });

  tearDown(() async {
    Ao3Check.close();
    revision.dispose();
    await library.dispose();
  });

  /// Opens the check over a plain background, the way the app shows it.
  Future<void> open(
    WidgetTester tester,
    _FakeCheckBrowser browser,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(Ao3Check.close);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      syncService: service,
      home: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: ColoredBox(color: Color(0xFF202020))),
          Ao3CheckBar(browser: browser, source: source),
        ],
      ),
    ));
    await settleAsync(tester, rounds: 10);
    unawaited(Ao3Check.open());
    await settleAsync(tester, rounds: 20);
    // Past the short wait before the app says the browser drew nothing.
    await tester.pump(const Duration(seconds: 2));
    await settleAsync(tester, rounds: 5);
  }

  testWidgets('the browser is shown, and a check stops the retry',
      (WidgetTester tester) async {
    final _FakeCheckBrowser browser = _FakeCheckBrowser();
    channel.answer = _answer(_read('challenge.html'), status: 403);

    await open(tester, browser);

    expect(browser.shown, isTrue);
    expect(find.text('Finish the AO3 check'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('ao3-check-done')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ao3-check-done')));
    await settleAsync(tester, rounds: 10);

    expect(
      find.text('AO3 still asks for a check. Finish it in the window, then '
          'try again.'),
      findsOneWidget,
    );
    expect(source.gate.isBlocked, isTrue);
  });

  testWidgets('after the check, one request answers and the wait ends',
      (WidgetTester tester) async {
    final _FakeCheckBrowser browser = _FakeCheckBrowser();
    channel.answer = _answer(_read('challenge.html'), status: 403);
    await open(tester, browser);
    await tester.tap(find.byKey(const ValueKey<String>('ao3-check-done')));
    await settleAsync(tester, rounds: 10);
    expect(source.gate.isBlocked, isTrue);

    // The person finished the check, so AO3 now shows the page.
    channel.answer = _answer(_read('success.html'));
    await tester.tap(find.byKey(const ValueKey<String>('ao3-check-done')));
    await settleAsync(tester, rounds: 10);

    expect(
      find.text('AO3 answered normally. Close this window and sync again.'),
      findsOneWidget,
    );
    expect(source.gate.isBlocked, isFalse);
  });

  testWidgets('an empty browser area says the browser did not draw',
      (WidgetTester tester) async {
    final _FakeCheckBrowser browser = _FakeCheckBrowser()..drew = false;
    await open(tester, browser);

    expect(
      find.text('The browser did not draw its page. Close this window and '
          'try again, or use Import page by page.'),
      findsOneWidget,
    );
  });

  testWidgets('Close hides the bar and puts the browser back',
      (WidgetTester tester) async {
    final _FakeCheckBrowser browser = _FakeCheckBrowser();
    await open(tester, browser);
    expect(find.byKey(const ValueKey<String>('ao3-check-bar')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('ao3-check-close')));
    await settleAsync(tester, rounds: 10);

    expect(Ao3Check.visible.value, isFalse);
    expect(browser.shown, isFalse);
    expect(find.byKey(const ValueKey<String>('ao3-check-bar')), findsNothing);
  });
}
