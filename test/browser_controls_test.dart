/// Browser controls: Back, Forward, Home, Save this page, the Browser check
/// screen, and pausing an import when a person moves by hand. No network.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/page_import/page_import_progress.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/ao3_browser_controls.dart';
import 'package:fic_tracker/ui/settings/browser_check_screen.dart';
import 'package:fic_tracker/ui/settings/page_import_browser.dart';
import 'package:fic_tracker/ui/settings/page_import_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

class _FakeControlBrowser extends PageImportBrowser {
  _FakeControlBrowser({required this.html});

  final String html;
  bool backAvail = false;
  bool forwardAvail = false;
  int backCalls = 0;
  int forwardCalls = 0;
  int homeCalls = 0;
  String? homeUser;
  String address = 'https://archiveofourown.org/users/fake_reader.7/bookmarks';
  String? savedPath;

  @override
  bool get supported => true;

  @override
  Future<void> open(Uri start) async {
    address = start.toString();
  }

  @override
  Future<PageSnapshot?> snapshot() async =>
      PageSnapshot(url: address, html: html);

  @override
  Widget view() => const ColoredBox(color: Color(0xFFEEEEEE));

  @override
  void dispose() {}

  @override
  Future<String?> signedInName() async => 'fake_reader.7';

  @override
  Future<bool> canGoBack() async => backAvail;

  @override
  Future<bool> canGoForward() async => forwardAvail;

  @override
  Future<String> currentAddress() async => address;

  @override
  Future<void> back() async {
    backCalls++;
  }

  @override
  Future<void> forward() async {
    forwardCalls++;
  }

  @override
  Future<void> home(String? username) async {
    homeCalls++;
    homeUser = username;
    address = username == null
        ? Ao3Urls.site
        : '${Ao3Urls.site}/users/$username/bookmarks';
  }

  @override
  Future<String?> savePage({Directory? folder}) async {
    final Directory target = folder!;
    target.createSync(recursive: true);
    final File file = File(p.join(target.path, 'saved-page.html'));
    file.writeAsStringSync(html);
    savedPath = file.path;
    return file.path;
  }
}

class _NeverAsked implements Ao3PageSource {
  @override
  Future<String> page(Uri uri) async => throw Ao3NotFound(uri.toString());

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => null;

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('No download in this test.');
}

class _NoSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Back and Forward gray out, then work; Home uses my name',
      (WidgetTester tester) async {
    final _FakeControlBrowser browser =
        _FakeControlBrowser(html: '<html><body>page</body></html>');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Ao3BrowserToolbar(
          browser: browser,
          username: 'fake_reader.7',
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    IconButton button(String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey<String>(key)));
    expect(button('browser-back').onPressed, isNull);
    expect(button('browser-forward').onPressed, isNull);
    expect(
        find.textContaining('/users/fake_reader.7/bookmarks'), findsOneWidget);

    browser.backAvail = true;
    browser.forwardAvail = true;
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(button('browser-back').onPressed, isNotNull);
    expect(button('browser-forward').onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('browser-back')));
    await tester.pump();
    expect(browser.backCalls, 1);

    await tester.tap(find.byKey(const ValueKey<String>('browser-forward')));
    await tester.pump();
    expect(browser.forwardCalls, 1);

    await tester.tap(find.byKey(const ValueKey<String>('browser-home')));
    await tester.pump();
    expect(browser.homeCalls, 1);
    expect(browser.homeUser, 'fake_reader.7');
    expect(
        find.textContaining('/users/fake_reader.7/bookmarks'), findsOneWidget);

    // Leave the toolbar so its refresh timer is stopped.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Save this page warns about private bookmarks and writes a file',
      (WidgetTester tester) async {
    final Directory temp = await tester.runAsync(
      () => Directory.systemTemp.createTemp('ft-save-page-'),
    ) as Directory;
    addTearDown(() async {
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });
    final _FakeControlBrowser browser = _FakeControlBrowser(
      html: '<html><body><h1>My private bookmarks</h1></body></html>',
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Ao3BrowserToolbar(
          browser: browser,
          username: 'fake_reader.7',
          saveFolder: temp,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.byKey(const ValueKey<String>('browser-save-page')));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('contains your private bookmarks'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(browser.savedPath, isNull);

    await tester.tap(find.byKey(const ValueKey<String>('browser-save-page')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('save-page-yes')));
    await tester.pumpAndSettle();

    expect(browser.savedPath, isNotNull);
    final File file = File(browser.savedPath!);
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), contains('My private bookmarks'));
    expect(find.textContaining(browser.savedPath!), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Browser check shows plain results and a working fix button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int checks = 0;
    int resets = 0;
    await tester.pumpWidget(MaterialApp(
      home: BrowserCheckScreen(
        check: () async {
          checks++;
          if (checks == 1) {
            return const BrowserCheckReport(
              runtime: '120.0.0.0',
              javaScriptWorks: false,
              cookiesWork: true,
              storageWorks: true,
              ao3Loaded: false,
              fix: BrowserFix.resetData,
            );
          }
          return const BrowserCheckReport(
            runtime: '120.0.0.0',
            javaScriptWorks: true,
            cookiesWork: true,
            storageWorks: true,
            ao3Loaded: true,
          );
        },
        onReset: () async {
          resets++;
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Browser engine'), findsOneWidget);
    expect(find.text('120.0.0.0'), findsOneWidget);
    expect(find.textContaining('Does not work'), findsOneWidget);
    expect(find.textContaining('Something needs attention'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('browser-check-fix')));
    await tester.pumpAndSettle();

    expect(resets, 1);
    expect(checks, 2);
    expect(find.text('Everything looks good.'), findsOneWidget);
  });

  testWidgets('a missing WebView2 runtime offers the Microsoft download',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: BrowserCheckScreen(
        check: () async => const BrowserCheckReport(
          runtimeError: 'The Microsoft WebView2 runtime is not installed.',
          fix: BrowserFix.getWebView2,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('not installed'), findsOneWidget);
    expect(find.text('Get Microsoft WebView2'), findsOneWidget);
  });

  testWidgets('moving by hand pauses the import and asks before it continues',
      (WidgetTester tester) async {
    final TestLibrary library = (await tester.runAsync(
      () => TestLibrary.open(factory: databaseFactoryFfiNoIsolate),
    ))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(1);
    addTearDown(revision.dispose);
    final SyncService service = SyncService(
      source: _NeverAsked(),
      sessionStore: _NoSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
    final String html = File(p.join('test', 'samples', 'ao3', 'success.html'))
        .readAsStringSync();
    final _FakeControlBrowser browser = _FakeControlBrowser(html: html);

    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      syncService: service,
      home: PageImportScreen(
        browser: browser,
        pollInterval: const Duration(milliseconds: 50),
      ),
    ));
    await settleAsync(tester, rounds: 30);

    await tester.tap(find.byKey(const ValueKey<String>('browser-home')));
    await settleAsync(tester, rounds: 20);

    expect(
      find.byKey(const ValueKey<String>('page-import-manual-question')),
      findsOneWidget,
    );
    expect(find.textContaining('The import is paused'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('page-import-continue-import')));
    await settleAsync(tester, rounds: 80);
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('page-import-manual-question')),
      findsNothing,
    );
    expect(find.textContaining('Imported page 1'), findsOneWidget);
  });
}
