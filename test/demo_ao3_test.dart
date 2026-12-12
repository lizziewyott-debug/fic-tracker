/// Demo mode and the AO3 page: the demo library must not offer one AO3 action.
///
/// The page had a note that said AO3 is not used, with the sign-in, import and
/// sync buttons right under it. Now the actions are gone while demo mode is on,
/// and each action also checks demo mode before it sends anything.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/ao3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// An AO3 reader that would fail the test if anything asked it for a page.
class _NeverAsked implements Ao3PageSource {
  final List<Uri> requested = <Uri>[];

  @override
  Future<String> page(Uri uri) async {
    requested.add(uri);
    throw Ao3NotFound(uri.toString());
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    requested.add(uri);
    return null;
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    requested.add(uri);
    throw const Ao3NetworkError('Demo mode must not download.');
  }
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

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;
  late _NeverAsked source;
  late SyncService service;

  setUp(() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    source = _NeverAsked();
    service = SyncService(
      source: source,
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

  Widget app(Widget home, {required bool demoMode}) {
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

  /// The actions that would ask AO3 for a page or post a sign-in.
  const List<String> ao3Actions = <String>[
    'ao3-sign-in',
    'ao3-sign-out',
    'import-all',
    'sync-now',
    'full-sync',
    'import-history-now',
    'check-authors-now',
    'open-gone-check',
    'add-link-button',
  ];

  testWidgets('the AO3 page in demo mode offers no AO3 action',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(const Ao3Screen(), demoMode: true));
    await settleAsync(tester, rounds: 40);

    expect(find.byKey(const ValueKey<String>('ao3-demo-note')), findsOneWidget);
    expect(find.textContaining('AO3 is not used in the demo library'),
        findsOneWidget);
    for (final String key in ao3Actions) {
      expect(find.byKey(ValueKey<String>(key)), findsNothing,
          reason: '$key must not be on the AO3 page in demo mode');
    }
    expect(source.requested, isEmpty);

    // The same page without demo mode still has the sign-in button, so the
    // test above is not passing because the page is empty.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app(const Ao3Screen(), demoMode: false));
    await settleAsync(tester, rounds: 40);
    expect(find.byKey(const ValueKey<String>('ao3-sign-in')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('import-all')), findsOneWidget);
  });
}
