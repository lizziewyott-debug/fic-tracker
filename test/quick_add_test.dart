/// Quick add: a link becomes a fic, and the library list is told to reload.
/// Demo mode asks AO3 nothing, even when "Sync now" is pressed.
///
/// The AO3 page is a saved sample page, so no network is used.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/common/quick_add_dialog.dart';
import 'package:fic_tracker/ui/settings/ao3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// Answers the saved pages, and nothing else.
class _FakeSource implements Ao3PageSource {
  _FakeSource(this.pages);

  final Map<String, String> pages;
  final List<Uri> requested = <Uri>[];

  @override
  Future<String> page(Uri uri) async {
    requested.add(uri);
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
    throw const Ao3NetworkError('This fake page source has no files.');
  }
}

class _FakeSession implements SessionStore {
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
  late _FakeSource source;
  late SyncService service;

  setUp(() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    final String page = File(p.join(
      'test',
      'fixtures',
      'ao3',
      'work_page.html',
    )).readAsStringSync();
    source = _FakeSource(<String, String>{
      Ao3Urls.workPage('1234567').toString(): page,
    });
    service = SyncService(
      source: source,
      sessionStore: _FakeSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
  });

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  /// The app shape: the scope sits above MaterialApp.
  Widget app(Widget home, {bool demoMode = false}) {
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
      syncService: service,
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

  Future<void> pumpWork(WidgetTester tester, Finder until) async {
    for (int i = 0; i < 80; i++) {
      if (until.evaluate().isNotEmpty) {
        return;
      }
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    fail('Did not find $until.');
  }

  testWidgets('a link adds the fic and the list is told to reload',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(
      Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: FilledButton(
              key: const ValueKey<String>('open-quick-add'),
              onPressed: () => showQuickAddDialog(
                context,
                AppScope.of(context).syncService,
              ),
              child: const Text('Quick add'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const ValueKey<String>('open-quick-add')));
    await pumpWork(
        tester, find.byKey(const ValueKey<String>('quick-add-link')));

    await tester.enterText(
      find.byKey(const ValueKey<String>('quick-add-link')),
      'https://archiveofourown.org/works/1234567',
    );
    await tester.tap(find.byKey(const ValueKey<String>('quick-add-go')));
    await pumpWork(
        tester, find.byKey(const ValueKey<String>('quick-add-added')));

    expect(
        find.byKey(const ValueKey<String>('quick-add-added')), findsOneWidget);
    // The list behind the box reloads, so the new fic shows at once.
    expect(revision.value, 1);
    final List<Work> works = (await tester.runAsync(library.workDao.all))!;
    expect(works, hasLength(1));
    expect(source.requested.single.toString(),
        Ao3Urls.workPage('1234567').toString());
  });

  testWidgets('demo mode asks AO3 nothing when Sync now is pressed',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(const Ao3Screen(), demoMode: true));
    await pumpWork(tester, find.byKey(const ValueKey<String>('sync-now')));

    await tester.tap(find.byKey(const ValueKey<String>('sync-now')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(source.requested, isEmpty, reason: 'no AO3 page was asked for');
    expect(find.textContaining('Demo mode is on, so AO3 is not used'),
        findsOneWidget);
  });
}
