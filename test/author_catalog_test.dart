/// Tests for the author catalog: the page reader, my markers, and the screen.
///
/// No network: a fake AO3 reader serves made-up pages, and every test uses a
/// real SQLite file in a temp folder.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/author_catalog.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/parse/author_page.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/author/author_catalog_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// Serves made-up pages by address. Any page it does not know is "not found".
class _FakeSource implements Ao3PageSource {
  _FakeSource(this.pages);

  Map<String, String> pages;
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
      page(Uri.parse('https://archiveofourown.org$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => pages[uri.toString()];

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('This fake page source has no files.');
}

class _FakeSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session value) async {}

  @override
  Future<void> clear() async {}
}

String row({
  required String id,
  required String title,
  String fandoms = 'Fandom A',
  String words = '1,234',
  String chapters = '2/5',
}) {
  return '''
<li id="work_$id" class="work blurb group" role="article">
  <div class="header module">
    <h4 class="heading"><a href="/works/$id">$title</a></h4>
    <h5 class="fandoms heading">
      <span class="landmark">Fandoms:</span>
      <a class="tag" href="/tags/a">$fandoms</a>
    </h5>
  </div>
  <dl class="stats">
    <dt>Words:</dt><dd>$words</dd>
    <dt>Chapters:</dt><dd>$chapters</dd>
  </dl>
</li>''';
}

String authorPage(List<String> rows, {bool next = false}) {
  return '''
<html><body>
<div id="main" class="user">
  <h2 class="heading">tester</h2>
  <ol class="work index group">${rows.join()}</ol>
  ${next ? '<ol class="pagination actions"><li class="next"><a href="?page=2" rel="next">Next</a></li></ol>' : ''}
</div>
</body></html>''';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the author page reader', () {
    test('reads the rows, the name and the next page', () {
      final ParsedAuthorPage page = const AuthorPageParser().parse(
        authorPage(
          <String>[
            row(id: '111', title: 'First fic'),
            row(
              id: '222',
              title: 'Second fic',
              fandoms: 'Fandom B',
              words: '12,345',
              chapters: '1/1',
            ),
          ],
          next: true,
        ),
      );

      expect(page.authorName, 'tester');
      expect(page.notFound, isFalse);
      expect(page.hasNextPage, isTrue);
      expect(page.items, hasLength(2));
      final AuthorPageItem first = page.items.first;
      expect(first.ao3Id, '111');
      expect(first.title, 'First fic');
      expect(first.fandoms, 'Fandom A');
      expect(first.wordCount, 1234);
      expect(first.chaptersPosted, 2);
      expect(first.chaptersTotal, 5);
      expect(first.isComplete, isFalse);

      final AuthorPageItem second = page.items.last;
      expect(second.ao3Id, '222');
      expect(second.fandoms, 'Fandom B');
      expect(second.wordCount, 12345);
      expect(second.isComplete, isTrue);
    });

    test('a broken row is left out, and the other rows stay', () {
      final ParsedAuthorPage page = const AuthorPageParser().parse(
        authorPage(<String>[
          '<li class="work blurb group"><h4 class="heading">No link here'
              '</h4></li>',
          row(id: '333', title: 'Good fic'),
        ]),
      );

      expect(page.items, hasLength(1));
      expect(page.items.single.ao3Id, '333');
      expect(page.hasNextPage, isFalse);
    });

    test('an unknown number of chapters is null, never a crash', () {
      final ParsedAuthorPage page = const AuthorPageParser().parse(
        authorPage(<String>[
          row(id: '444', title: 'Open ended', chapters: '3/?'),
        ]),
      );

      expect(page.items.single.chaptersPosted, 3);
      expect(page.items.single.chaptersTotal, isNull);
      expect(page.items.single.isComplete, isFalse);
    });

    test('AO3 saying "not found" is reported as such', () {
      final ParsedAuthorPage page = const AuthorPageParser().parse(
        '<html><body>Sorry! We couldn\'t find the page you were looking '
        'for.</body></html>',
      );

      expect(page.notFound, isTrue);
      expect(page.items, isEmpty);
    });
  });

  group('the author catalog', () {
    late TestLibrary library;
    late _FakeSource source;
    late SyncService sync;

    Future<void> addWork({
      required String ao3Id,
      required String title,
      ReadingStatus status = ReadingStatus.unread,
      int? chapter,
      int? total,
      bool gone = false,
    }) async {
      await library.workDao.insert(
        Work(
          ao3Id: ao3Id,
          title: title,
          readingStatus: status,
          currentChapter: chapter,
          chaptersTotal: total,
          isDeletedOnAo3: gone,
        ),
      );
    }

    setUp(() async {
      library = await TestLibrary.open();
      source = _FakeSource(<String, String>{});
      sync = SyncService(
        source: source,
        sessionStore: _FakeSession(),
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
      );
    });

    tearDown(() async {
      await library.dispose();
    });

    test('my markers come from the library', () async {
      await addWork(
        ao3Id: '111',
        title: 'Finished fic',
        status: ReadingStatus.read,
        chapter: 5,
        total: 5,
      );
      await addWork(
        ao3Id: '222',
        title: 'Gone fic',
        status: ReadingStatus.reading,
        gone: true,
      );
      await addWork(ao3Id: '333', title: 'Waiting fic');

      source.pages = <String, String>{
        'https://archiveofourown.org/users/tester/works?page=1': authorPage(
          <String>[
            row(id: '111', title: 'Finished fic'),
            row(id: '222', title: 'Gone fic'),
            row(id: '333', title: 'Waiting fic'),
            row(id: '444', title: 'New fic'),
          ],
        ),
      };

      final AuthorCatalogPage page = await AuthorCatalog(
        sync: sync,
        works: library.workDao,
      ).load('tester');

      expect(page.authorName, 'tester');
      expect(page.rows, hasLength(4));
      expect(page.rows[0].inLibrary, isTrue);
      expect(page.rows[0].isRead, isTrue);
      expect(page.rows[0].gone, isFalse);
      expect(page.rows[0].workId, isNotNull);
      expect(page.rows[1].inLibrary, isTrue);
      expect(page.rows[1].gone, isTrue);
      expect(page.rows[2].inLibrary, isTrue);
      expect(page.rows[2].isRead, isFalse);
      expect(page.rows[3].inLibrary, isFalse);
      expect(page.rows[3].workId, isNull);
    });

    test('a fic at its last chapter counts as read', () async {
      await addWork(
        ao3Id: '555',
        title: 'Last chapter',
        status: ReadingStatus.reading,
        chapter: 10,
        total: 10,
      );
      source.pages = <String, String>{
        'https://archiveofourown.org/users/tester/works?page=1': authorPage(
          <String>[
            row(id: '555', title: 'Last chapter'),
            row(id: '556', title: 'Nearly done'),
          ],
        ),
      };

      final AuthorCatalogPage page = await AuthorCatalog(
        sync: sync,
        works: library.workDao,
      ).load('tester');

      expect(page.rows.first.isRead, isTrue);
      expect(page.rows.last.isRead, isFalse);
    });

    test('the next page address is passed to AO3', () async {
      source.pages = <String, String>{
        'https://archiveofourown.org/users/tester/works?page=2': authorPage(
          <String>[row(id: '777', title: 'Page two fic')],
        ),
      };

      final AuthorCatalogPage page = await AuthorCatalog(
        sync: sync,
        works: library.workDao,
      ).load('tester', page: 2);

      expect(page.rows.single.item.ao3Id, '777');
      expect(source.requested.single.toString(),
          'https://archiveofourown.org/users/tester/works?page=2');
    });
  });

  group('the author catalog screen', () {
    late TestLibrary library;
    late _FakeSource source;
    late SyncService sync;
    late ThemeController themes;
    late TestDownloads parts;
    late ValueNotifier<int> revision;

    setUp(() async {
      library = await TestLibrary.open();
      source = _FakeSource(<String, String>{});
      sync = SyncService(
        source: source,
        sessionStore: _FakeSession(),
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
      );
      themes = ThemeController(library.settings);
      await themes.load();
      revision = ValueNotifier<int>(0);
      parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
    });

    tearDown(() async {
      revision.dispose();
      await library.dispose();
    });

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
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pump();
    }

    testWidgets('a row opens, and the back arrow returns', (tester) async {
      source.pages = <String, String>{
        'https://archiveofourown.org/users/tester/works?page=1': authorPage(
          <String>[
            row(id: '111', title: 'Finished fic'),
            row(id: '444', title: 'New fic'),
          ],
        ),
      };

      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => library.workDao.insert(
            const Work(ao3Id: '111', title: 'Finished fic'),
          ));

      await tester.pumpWidget(
        AppScope(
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
          syncService: sync,
          downloads: parts.downloads,
          downloadQueue: parts.downloadQueue,
          downloadStore: parts.downloadStore,
          readerStore: parts.readerStore,
          child: MaterialApp(
            theme: buildAppTheme(themes.lightPalette),
            home: Scaffold(
              body: Builder(
                builder: (BuildContext context) => Center(
                  child: TextButton(
                    onPressed: () =>
                        AuthorCatalogScreen.open(context, 'tester'),
                    child: const Text('Open author'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open author'));
      await pumpWork(
        tester,
        until: () => find.text('Finished fic').evaluate().isNotEmpty,
      );

      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Author: tester'), findsOneWidget);
      expect(find.text('In my library'), findsOneWidget);
      expect(find.text('Not in my library'), findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('author-add-444')), findsOneWidget);
      expect(find.textContaining('at least 10 seconds apart'), findsOneWidget);

      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Open author'), findsOneWidget);
    });

    testWidgets('a fic in my library can be ticked, and the bar appears',
        (WidgetTester tester) async {
      source.pages = <String, String>{
        'https://archiveofourown.org/users/tester/works?page=1': authorPage(
          <String>[
            row(id: '111', title: 'Finished fic'),
            row(id: '444', title: 'New fic'),
          ],
        ),
      };

      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => library.workDao.insert(
            const Work(ao3Id: '111', title: 'Finished fic'),
          ));

      await tester.pumpWidget(
        AppScope(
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
          syncService: sync,
          downloads: parts.downloads,
          downloadQueue: parts.downloadQueue,
          downloadStore: parts.downloadStore,
          readerStore: parts.readerStore,
          child: MaterialApp(
            theme: buildAppTheme(themes.lightPalette),
            home: const AuthorCatalogScreen(authorName: 'tester'),
          ),
        ),
      );

      await pumpWork(
        tester,
        until: () => find.text('Finished fic').evaluate().isNotEmpty,
      );

      expect(find.byKey(const ValueKey<String>('bulk2-count')), findsNothing);
      // Only a fic that is in my library has a tick: the other one has no
      // work to change yet.
      expect(find.byKey(const ValueKey<String>('author-tick-111')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('author-tick-444')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('author-tick-111')));
      await pumpWork(tester, rounds: 10);

      expect(find.text('1 fic selected'), findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('bulk2-actions')), findsOneWidget);
    });
  });
}
