/// The page-by-page screen: it reads the page on screen, counts progress, and
/// pauses and continues. No real browser and no network.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/page_import/page_import_progress.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/page_import_browser.dart';
import 'package:fic_tracker/ui/settings/page_import_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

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
      throw const Ao3NetworkError('A page import must not download.');
}

class _NoSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

/// A browser with a page I can swap, as if I turned to the next one.
class _FakeBrowser implements PageImportBrowser {
  _FakeBrowser({required this.html});

  final String html;
  String url = 'https://archiveofourown.org/users/me/bookmarks';
  bool opened = false;

  void turnTo(int page) {
    url = 'https://archiveofourown.org/users/me/bookmarks?page=$page';
  }

  @override
  bool get supported => true;

  @override
  Future<void> open(Uri start) async {
    opened = true;
  }

  @override
  Future<PageSnapshot?> snapshot() async => PageSnapshot(url: url, html: html);

  @override
  Widget view() => const ColoredBox(color: Color(0xFFEEEEEE));

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;
  late SyncService service;

  setUp(() async {
    library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    service = SyncService(
      source: _NeverAsked(),
      sessionStore: _NoSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
  });

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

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

  Future<void> open(WidgetTester tester, PageImportBrowser browser) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(PageImportScreen(
        browser: browser,
        pollInterval: const Duration(milliseconds: 50),
      )),
    );
    await settleAsync(tester, rounds: 30);
  }

  testWidgets('the page on screen is read, then the next one too',
      (WidgetTester tester) async {
    final _FakeBrowser browser = _FakeBrowser(html: _read('success.html'));
    await open(tester, browser);

    expect(browser.opened, isTrue);
    expect(find.text('Nothing imported yet'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('page-import-read')));
    await settleAsync(tester, rounds: 10);
    expect(find.text('Page 1 of 1 imported'), findsOneWidget);

    browser.turnTo(2);
    await settleAsync(tester, rounds: 10);

    expect(find.text('Page 2 of 2 imported'), findsOneWidget);
    expect(
      find.textContaining('Imported page 2'),
      findsOneWidget,
    );
  });

  testWidgets('Pause stops reading, and Continue reads the page again',
      (WidgetTester tester) async {
    final _FakeBrowser browser = _FakeBrowser(html: _read('success.html'));
    await open(tester, browser);
    await tester.tap(find.byKey(const ValueKey<String>('page-import-read')));
    await settleAsync(tester, rounds: 10);

    await tester.tap(find.byKey(const ValueKey<String>('page-import-pause')));
    await tester.pump();
    expect(
      find.textContaining('Paused. Your progress is saved'),
      findsOneWidget,
    );

    browser.turnTo(2);
    await settleAsync(tester, rounds: 10);
    expect(find.text('Page 1 of 1 imported'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('page-import-pause')));
    await settleAsync(tester, rounds: 10);

    expect(find.text('Page 2 of 2 imported'), findsOneWidget);
  });

  testWidgets('a retry-later page stops automatic reading until I act',
      (WidgetTester tester) async {
    final _FakeBrowser browser = _FakeBrowser(
      html: '<html><body><p>AO3 says: try again later.</p></body></html>',
    );
    await open(tester, browser);

    await tester.tap(find.byKey(const ValueKey<String>('page-import-read')));
    await settleAsync(tester, rounds: 10);

    expect(find.textContaining('AO3 asked you to try again later'),
        findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Nothing imported yet'), findsOneWidget);

    // Turning to another page does not auto-read while it is paused.
    browser.turnTo(2);
    await settleAsync(tester, rounds: 10);
    expect(find.text('Nothing imported yet'), findsOneWidget);
    expect(await library.workDao.all(), isEmpty);
  });

  testWidgets('saved progress is shown when I come back',
      (WidgetTester tester) async {
    await PageImportStore(library.settings).save(
      PageImportProgress(
        page: 3,
        totalPages: 12,
        imported: 55,
        updatedAt: DateTime(2026, 12, 13),
      ),
    );
    final _FakeBrowser browser = _FakeBrowser(html: _read('success.html'));

    await open(tester, browser);

    expect(find.text('Page 3 of 12 imported'), findsOneWidget);
  });
}
