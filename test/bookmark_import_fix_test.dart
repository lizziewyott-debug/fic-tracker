/// Tests for the bookmark import fixes: real AO3 user name in addresses,
/// shown-page browser reading, separate bookmark details, conflicts, fail-loud
/// empty pages, redaction, filters and export columns.
///
/// No network and no real AO3 page. The fixture `bookmarks_full.html` is
/// invented markup that copies AO3's classes.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/diagnose/page_redactor.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/parse/ao3_parser.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/bookmark_conflict_dao.dart';
import 'package:fic_tracker/core/models/bookmark_conflict.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/bookmark_conflict_screen.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/export/export_rows.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/bookmark_import_store.dart';
import 'package:fic_tracker/core/sync/bookmark_mapper.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

const Ao3Parser parser = Ao3Parser();

String fixture(String name) =>
    File(p.join('test', 'fixtures', 'ao3', name)).readAsStringSync();

class _Session implements SessionStore {
  _Session(this.session);
  final Ao3Session? session;

  @override
  Future<Ao3Session?> load() async => session;

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

class _ShownSource implements Ao3PageSource, Ao3ShownPageSource {
  _ShownSource(this.pages, {this.failures = const <String, Object>{}});

  final Map<String, String> pages;
  final Map<String, Object> failures;
  final List<Uri> shown = <Uri>[];
  int fetched = 0;

  @override
  Future<String> shownPage(Uri uri) async {
    shown.add(uri);
    final Object? failure = failures[uri.toString()];
    if (failure is Exception) {
      throw failure;
    }
    final String? html = pages[uri.toString()];
    if (html == null) {
      throw Ao3NotFound(uri.toString());
    }
    return html;
  }

  @override
  Future<String> page(Uri uri) async {
    fetched++;
    throw Ao3NetworkError('A bookmark import must use the shown page: $uri');
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    if (uri.path.contains('/works/')) {
      return '<html><body><h2 class="title">Work page</h2>'
          '<dl class="work meta group"><dt>Additional Tags:</dt>'
          '<dd class="freeform"><a class="tag" href="/tags/Fluff">Fluff</a>'
          '</dd></dl></body></html>';
    }
    return null;
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    throw const Ao3NetworkError('A test does not download files.');
  }
}

String _page(
  List<String> items, {
  String count = '1 - 1 of 1 Bookmarks',
}) {
  return '<html><body><div class="bookmarks-index">'
      '<h2 class="landmark heading">My Bookmarks</h2>'
      '<h3 class="heading">$count</h3>'
      '<ol class="bookmark index group">${items.join()}</ol>'
      '</div></body></html>';
}

String _item({
  String id = '7001',
  String title = 'A Made-up Work',
  List<String> workTags = const <String>['Fluff'],
  List<String> bookmarkTags = const <String>[],
  String? ao3Note,
  bool rec = false,
  bool private = false,
}) {
  final String tagList = workTags
      .map((String tag) =>
          '<li class="freeforms"><a class="tag" href="/tags/$tag">$tag</a></li>')
      .join();
  final String mine = bookmarkTags
      .map((String tag) => '<li><a class="tag">$tag</a></li>')
      .join();
  final String mineHtml =
      mine.isEmpty ? '' : '<ul class="meta tags commas">$mine</ul>';
  final String noteHtml = ao3Note == null
      ? ''
      : '<blockquote class="userstuff notes">$ao3Note</blockquote>';
  final String recHtml = rec ? '<span class="rec">Rec</span>' : '';
  final String privateHtml =
      private ? '<span class="private">Private Bookmark</span>' : '';
  return '<li class="bookmark blurb group" id="bookmark_$id">'
      '<div class="header module">'
      '<h4 class="heading"><a href="/works/$id">$title</a> by '
      '<a rel="author" href="/users/made_up_author">made_up_author</a></h4>'
      '<ul class="tags commas">$tagList</ul>'
      '<p class="datetime">2026-03-01</p></div>'
      '<div class="user module group">'
      '$mineHtml$noteHtml'
      '<p class="status">$recHtml$privateHtml</p>'
      '<p class="datetime">04 Mar 2026</p>'
      '</div></li>';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parser on AO3 template markup', () {
    test('bookmark tags, work tags and bookmark details stay separate', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(fixture('bookmarks_full.html'), page: 1);
      expect(page.totalPages, 2);
      expect(page.totalBookmarks, 21);
      expect(page.bookmarks, hasLength(2));

      final ParsedBookmark full = page.bookmarks.first;
      expect(full.ao3Id, '9001');
      expect(full.title, 'The Lantern in the Snow');
      expect(full.bookmarkTags, <String>['comfort read', '冬の夜']);
      expect(full.bookmarkNotes, 'Read this on a rainy night.\nSecond line.');
      expect(full.bookmarkedAt, DateTime(2026, 3, 4));
      expect(full.lastUpdated, DateTime(2026, 3, 1));
      expect(full.isPrivate, isTrue);
      expect(full.isRec, isTrue);
      expect(full.bookmarkCollections, 'Cozy Reads, Winter Nights');
      expect(full.bookmarkId, '501');
      expect(full.seriesName, 'Lantern Tales');
      expect(full.seriesId, '77');
      expect(full.seriesPosition, 2);
      expect(full.isExternal, isFalse);

      // Work tags, including freeforms, and none of my bookmark tags.
      expect(
        full.tags.map((ParsedTag t) => '${t.kind.name}:${t.name}'),
        <String>[
          'fandom:Original Work',
          'warning:No Archive Warnings Apply',
          'relationship:A/B',
          'character:C',
          'freeform:Fluff',
        ],
      );

      final ParsedBookmark external = page.bookmarks.last;
      expect(external.isExternal, isTrue);
      expect(external.ao3Id, isNull);
      expect(external.workUrl, 'https://archiveofourown.org/external_works/88');
      expect(external.isRec, isTrue);
      expect(external.isPrivate, isFalse);
      expect(external.bookmarkedAt, DateTime(2026, 2, 5));
      expect(external.bookmarkTags, isEmpty);
    });

    test('an empty page with a count is flagged, never taken as empty', () {
      final ParsedBookmarkPage page = parser.parseBookmarkPage(
        fixture('bookmarks_empty_with_count.html'),
        page: 1,
      );
      expect(page.bookmarks, isEmpty);
      expect(page.totalBookmarks, 21);
      expect(page.unexpectedEmpty, isTrue);
    });

    test('bookmark notes keep line breaks and do not fake private status', () {
      final ParsedBookmarkPage page = parser.parseBookmarkPage(
        _page(<String>[
          _item(
            id: '7301',
            ao3Note: 'line one<br>line two<p>new paragraph</p>'
                ' This is a Private Bookmark note.',
          ),
        ]),
      );
      final ParsedBookmark note = page.bookmarks.single;
      expect(note.bookmarkNotes,
          'line one\nline two\nnew paragraph\nThis is a Private Bookmark note.');
      expect(note.isPrivate, isFalse);
    });

    test('an empty page with only a pager is flagged too', () {
      const String html = '<html><body><div class="bookmarks-index">'
          '<h2 class="landmark heading">My Bookmarks</h2>'
          '<ol class="bookmark index group"></ol>'
          '<ol class="pagination"><li><a href="?page=1">1</a></li>'
          '<li><a href="?page=2">2</a></li></ol>'
          '</div></body></html>';
      final ParsedBookmarkPage page = parser.parseBookmarkPage(html, page: 1);
      expect(page.totalBookmarks, isNull);
      expect(page.totalPages, 2);
      expect(page.unexpectedEmpty, isTrue);
    });

    test('a singular bookmark count is read and note text is not a count', () {
      expect(
        parser
            .parseBookmarkPage(
              _page(<String>[_item(id: '7302')], count: '1 Bookmark'),
            )
            .totalBookmarks,
        1,
      );
      final ParsedBookmarkPage tricky = parser.parseBookmarkPage(
        _page(
          <String>[
            _item(id: '7303', ao3Note: 'of 999 Bookmarks in my note'),
          ],
          count: '',
        ),
      );
      expect(tricky.totalBookmarks, isNull);
    });
  });

  group('automatic import through the shown page', () {
    late TestLibrary library;
    late SyncService service;
    late _ShownSource source;
    late Directory diagnostics;

    Future<void> open(
      Map<String, String> pages, {
      Map<String, Object> failures = const <String, Object>{},
    }) async {
      library = await TestLibrary.open();
      source = _ShownSource(pages, failures: failures);
      diagnostics = Directory.systemTemp.createTempSync('fic_tracker_test_');
      service = SyncService(
        source: source,
        sessionStore: _Session(const Ao3Session(
          cookie: 'session=abc',
          username: 'made_up_reader',
        )),
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
        conflictDao: BookmarkConflictDao(library.database),
        diagnosticsFolder: diagnostics,
      );
    }

    tearDown(() async {
      if (diagnostics.existsSync()) {
        diagnostics.deleteSync(recursive: true);
      }
      await library.dispose();
    });

    test('reads the real user address, page by page, in the browser', () async {
      final Map<String, String> pages = <String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString():
            fixture('bookmarks_full.html'),
        Ao3Urls.bookmarkPage('made_up_reader', 2).toString(): _page(
            <String>[_item(id: '9003', title: 'Last Work')],
            count: '21 - 21 of 21 Bookmarks'),
      };
      await open(pages);

      final result = await service.importAll();

      expect(result.error, isNull);
      expect(result.needsSignIn, isFalse);
      expect(
        source.shown.map((Uri uri) => uri.toString()).toList(),
        <String>[
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=1',
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=2',
        ],
      );
      expect(source.fetched, 0);

      final List<Work> works = await library.workDao.all();
      expect(works, hasLength(3));
      final Work full = works.firstWhere((Work w) => w.ao3Id == '9001');
      expect(full.notes, isNull, reason: 'AO3 note is not my own note');
      expect(full.bookmarkNotes, 'Read this on a rainy night.\nSecond line.');
      expect(full.bookmarkedAt, DateTime(2026, 3, 4));
      expect(full.bookmarkPrivate, isTrue);
      expect(full.bookmarkRec, isTrue);
      expect(full.bookmarkCollections, 'Cozy Reads, Winter Nights');
      expect(full.bookmarkTags.map((Tag t) => t.name),
          <String>['comfort read', '冬の夜']);
      expect(full.workTags.map((Tag t) => t.name), contains('Fluff'));
      expect(
        full.bookmarkTags.map((Tag t) => t.name),
        isNot(contains('Fluff')),
      );

      expect(result.worksSeen, 3);
      expect(result.bookmarksWithTags, 1);
      expect(result.summary, contains('3 bookmarks read'));
      expect(result.summary, contains('1 with bookmark tags'));
      final BookmarkImportProgress saved =
          await BookmarkImportStore(library.settings).load();
      expect(saved.started, isFalse, reason: 'a finished import is cleared');
    });

    test('a routine sync does not raise a false count mismatch', () async {
      final Map<String, String> pages = <String, String>{
        for (int page = 1; page <= SyncService.routineMaxPages; page++)
          Ao3Urls.bookmarkPage('made_up_reader', page).toString(): _page(
            <String>[_item(id: '${9010 + page}')],
            count: '$page - $page of 50 Bookmarks',
          ),
      };
      await open(pages);

      final SyncOutcome outcome = await service.syncNow();

      expect(outcome.error, isNull);
      expect(outcome.worksSeen, SyncService.routineMaxPages);
      expect(outcome.message ?? '', isNot(contains('AO3 says')));
    });

    test('continues from the saved stopped page', () async {
      await open(<String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 2).toString(): _page(
          <String>[
            _item(id: '7102', bookmarkTags: <String>['mine']),
          ],
          count: '2 - 2 of 2 Bookmarks',
        ),
      });
      final BookmarkImportStore store = BookmarkImportStore(library.settings);
      await store.save(const BookmarkImportProgress(
        page: 1,
        totalPages: 2,
        seen: 1,
        withTags: 1,
      ));

      final result = await service.importAll();

      expect(result.error, isNull);
      expect(source.shown.single.toString(),
          'https://archiveofourown.org/users/made_up_reader/bookmarks?page=2');
      expect(result.worksSeen, 2);
      expect(result.bookmarksWithTags, 2);
      expect((await store.load()).started, isFalse);
    });

    test('a page with no bookmarks but a count stops and saves a redacted page',
        () async {
      const String secretHtml = '<html><body>'
          '<div id="greeting"><a href="/users/made_up_reader">'
          'made_up_reader</a></div>'
          '<div class="bookmarks-index">'
          '<h3 class="heading">1 - 20 of 21 Bookmarks</h3>'
          '<ol class="bookmark index group"></ol>'
          '<blockquote class="userstuff notes">secret bookmark note</blockquote>'
          '</div></body></html>';
      await open(<String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString(): secretHtml,
      });

      final result = await service.importAll();

      expect(result.error, contains('showed none'));
      expect(result.error, contains('Nothing was changed'));
      expect(result.worksSeen, 0);
      expect(await library.workDao.all(), isEmpty);
      final List<FileSystemEntity> files = diagnostics.listSync();
      expect(files, hasLength(1));
      final String saved = File(files.single.path).readAsStringSync();
      expect(saved, contains('bookmarks-index'));
      expect(saved, isNot(contains('made_up_reader')));
      expect(saved, isNot(contains('secret bookmark note')));
      expect(saved, contains('[removed]'));
    });

    test('a sync keeps my labels, mood tags and trope tags, and a missing date',
        () async {
      final Map<String, String> pages = <String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString():
            _page(<String>[_item(id: '7401')]),
      };
      await open(pages);
      expect((await service.importAll()).error, isNull);
      final Work imported = (await library.workDao.all()).single;
      expect(imported.lastUpdated, DateTime(2026, 3, 1));

      // My own tags live on the same work as AO3's tags.
      await library.workDao.update(imported.copyWith(
        tags: <Tag>[
          ...imported.tags,
          const Tag(name: 'my label', kind: TagKind.customLabel),
          const Tag(name: 'cozy', kind: TagKind.mood),
          const Tag(name: 'only one bed', kind: TagKind.trope),
        ],
      ));

      // AO3 shows no work date this time, and adds a bookmark tag.
      pages[Ao3Urls.bookmarkPage('made_up_reader', 1).toString()] = _page(
        <String>[
          _item(id: '7401', bookmarkTags: <String>['new bookmark tag']),
        ],
      ).replaceAll('<p class="datetime">2026-03-01</p>', '');
      expect((await service.importAll()).error, isNull);

      final Work after = (await library.workDao.all()).single;
      expect(after.lastUpdated, DateTime(2026, 3, 1),
          reason: 'a missing date must not wipe the old one');
      expect(after.bookmarkTags.map((Tag t) => t.name),
          <String>['new bookmark tag']);
      for (final (String name, TagKind kind) in <(String, TagKind)>[
        ('my label', TagKind.customLabel),
        ('cozy', TagKind.mood),
        ('only one bed', TagKind.trope),
      ]) {
        expect(
          after.tags.any((Tag t) => t.name == name && t.kind == kind),
          isTrue,
          reason: '$name must stay through a sync',
        );
      }
    });

    test('an empty page with only a pager says pages, not null bookmarks',
        () async {
      const String html = '<html><body><div class="bookmarks-index">'
          '<h2 class="landmark heading">My Bookmarks</h2>'
          '<ol class="bookmark index group"></ol>'
          '<ol class="pagination"><li><a href="?page=1">1</a></li>'
          '<li><a href="?page=2">2</a></li></ol>'
          '</div></body></html>';
      await open(<String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString(): html,
      });

      final result = await service.importAll();

      expect(result.error, contains('has 2 pages'));
      expect(result.error, isNot(contains('null')));
      expect(await library.workDao.all(), isEmpty);
    });

    test('a browser check stops the import and changes no work', () async {
      await open(
        <String, String>{},
        failures: <String, Object>{
          Ao3Urls.bookmarkPage('made_up_reader', 1).toString():
              const Ao3Challenge(),
        },
      );

      final result = await service.importAll();

      expect(result.error, contains('browser check'));
      expect(await library.workDao.all(), isEmpty);
      expect((await BookmarkImportStore(library.settings).load()).started,
          isFalse);
    });

    test('a sign-in page stops the import and changes no work', () async {
      await open(
        <String, String>{},
        failures: <String, Object>{
          Ao3Urls.bookmarkPage('made_up_reader', 1).toString():
              const Ao3NeedsSignIn(),
        },
      );

      final result = await service.importAll();

      expect(result.needsSignIn, isTrue);
      expect(await library.workDao.all(), isEmpty);
    });

    test('a failure on page 2 stops, saves progress and changes no work',
        () async {
      final String page2 = Ao3Urls.bookmarkPage('made_up_reader', 2).toString();
      final Map<String, String> pages = <String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString():
            fixture('bookmarks_full.html'),
      };
      await open(
        pages,
        failures: <String, Object>{
          page2: const Ao3RateLimited(
            message: 'AO3 asked the app to try again later.',
          ),
        },
      );

      final first = await service.importAll();

      expect(first.error, contains('slow down'));
      expect((await library.workDao.all()), hasLength(2));
      final BookmarkImportProgress saved =
          await BookmarkImportStore(library.settings).load();
      expect(saved.started, isTrue);
      expect(saved.page, 1);
      expect(saved.totalPages, 2);
      expect(saved.seen, 2);

      // The rate limit is gone: the next import continues at page 2 only.
      source.failures.clear();
      pages[page2] = _page(
        <String>[_item(id: '9003', title: 'Last Work')],
        count: '21 - 21 of 21 Bookmarks',
      );
      final second = await service.importAll();

      expect(second.error, isNull);
      expect(second.worksSeen, 3);
      expect(source.shown.last.toString(), page2);
      expect(source.shown, hasLength(3));
      expect(await library.workDao.all(), hasLength(3));
      expect((await BookmarkImportStore(library.settings).load()).started,
          isFalse);
    });

    test('after I use AO3 tags, the next sync keeps them with no new conflict',
        () async {
      final Map<String, String> pages = <String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString(): _page(
          <String>[
            _item(id: '7501', bookmarkTags: <String>['old tag']),
          ],
        ),
      };
      await open(pages);
      expect((await service.importAll()).error, isNull);
      final Work imported = (await library.workDao.all()).single;
      await library.workDao.update(imported.copyWith(
        tags: <Tag>[
          ...imported.workTags,
          const Tag(name: 'my tag', kind: TagKind.bookmark),
        ],
      ));
      pages[Ao3Urls.bookmarkPage('made_up_reader', 1).toString()] = _page(
        <String>[
          _item(id: '7501', bookmarkTags: <String>['new ao3 tag']),
        ],
      );
      expect((await service.importAll()).error, isNull);
      final Work conflicted = (await library.workDao.all()).single;
      final BookmarkConflictDao dao = BookmarkConflictDao(library.database);
      expect(await dao.count(), 1);

      // Same choice the conflict screen makes: use AO3's tags.
      final List<Tag> workTags = conflicted.tags
          .where((Tag tag) => tag.kind != TagKind.bookmark)
          .toList();
      await library.workDao.update(conflicted.copyWith(
        tags: <Tag>[
          ...workTags,
          const Tag(name: 'new ao3 tag', kind: TagKind.bookmark),
        ],
        bookmarkTagsAo3: BookmarkMapper.encodeTagNames(<String>['new ao3 tag']),
      ));
      await dao.removeForWork(conflicted.id!);

      final again = await service.importAll();
      expect(again.error, isNull);
      expect(await dao.count(), 0);
      final Work after = (await library.workDao.all()).single;
      expect(
          after.bookmarkTags.map((Tag t) => t.name), <String>['new ao3 tag']);
    });

    test('a bookmark tag edit and AO3 change are both kept for my choice',
        () async {
      final Map<String, String> pages = <String, String>{
        Ao3Urls.bookmarkPage('made_up_reader', 1).toString(): _page(
          <String>[
            _item(
              id: '7201',
              bookmarkTags: <String>['old tag'],
              ao3Note: 'AO3 old note',
            ),
          ],
        ),
      };
      await open(pages);
      expect((await service.importAll()).error, isNull);
      final Work imported = (await library.workDao.all()).single;
      expect(imported.bookmarkTags.single.name, 'old tag');
      expect(imported.bookmarkNotes, 'AO3 old note');

      // My app edits: change the bookmark tags and the bookmark note locally.
      final List<Tag> workTags = imported.workTags.toList(growable: false);
      await library.workDao.update(imported.copyWith(
        notes: 'my own note',
        bookmarkNotes: 'my edited note',
        tags: <Tag>[
          ...workTags,
          const Tag(name: 'my tag', kind: TagKind.bookmark),
        ],
      ));

      // Now AO3 also changes both values.
      pages[Ao3Urls.bookmarkPage('made_up_reader', 1).toString()] = _page(
        <String>[
          _item(
            id: '7201',
            bookmarkTags: <String>['new ao3 tag'],
            ao3Note: 'AO3 new note',
          ),
        ],
      );
      final result = await service.importAll();
      expect(result.error, isNull);

      final Work after = (await library.workDao.all()).single;
      expect(after.bookmarkTags.map((Tag t) => t.name), <String>['my tag']);
      expect(after.bookmarkNotes, 'my edited note');
      expect(after.notes, 'my own note');
      final List<dynamic> conflicts =
          await BookmarkConflictDao(library.database).list();
      expect(conflicts, hasLength(2));
      final dynamic tagsConflict =
          conflicts.firstWhere((dynamic c) => c.field == 'bookmark_tags');
      expect(tagsConflict.theirs, contains('new ao3 tag'));
      final dynamic notesConflict =
          conflicts.firstWhere((dynamic c) => c.field == 'bookmark_notes');
      expect(notesConflict.theirs, 'AO3 new note');
    });
  });

  test('the page redactor removes personal parts', () {
    final String out = PageRedactor.redact(
      fixture('bookmarks_full.html'),
      username: 'made_up_reader',
    );
    expect(out, contains('bookmarks-index'));
    expect(out, isNot(contains('made_up_reader')));
    expect(out, isNot(contains('Read this on a rainy night')));
    expect(out, isNot(contains('comfort read')));
  });

  group('bookmark tags stay apart from work tags', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
    });

    tearDown(() async {
      await library.dispose();
    });

    test('the same name can be a work tag or a bookmark tag', () async {
      await library.workDao.insert(const Work(
        title: 'Bookmark tag fic',
        tags: <Tag>[Tag(name: 'shared', kind: TagKind.bookmark)],
      ));
      await library.workDao.insert(const Work(
        title: 'Work tag fic',
        tags: <Tag>[Tag(name: 'shared', kind: TagKind.freeform)],
      ));

      final List<Work> byBookmark = await library.workDao
          .list(const WorkQuery(bookmarkTags: <String>{'shared'}));
      expect(byBookmark.map((Work w) => w.title), <String>['Bookmark tag fic']);

      final List<Work> byWorkTag = await library.workDao
          .list(const WorkQuery(allTags: <String>{'shared'}));
      expect(byWorkTag.map((Work w) => w.title), <String>['Work tag fic']);
    });

    test('exports carry AO3 bookmark details in their own columns', () {
      final List<List<ExportCell>> rows = exportRows(<Work>[
        Work(
          title: 'Export me',
          bookmarkNotes: 'AO3 note',
          bookmarkedAt: DateTime(2026, 3, 4),
          bookmarkPrivate: true,
          bookmarkRec: true,
          tags: const <Tag>[
            Tag(name: 'comfort read', kind: TagKind.bookmark),
          ],
        ),
      ]);
      final List<ExportCell> row = rows.single;
      expect(row.length, kExportHeaders.length);
      expect(
          row[kExportHeaders.indexOf('My bookmark tags')].text, 'comfort read');
      expect(row[kExportHeaders.indexOf('AO3 bookmark note')].text, 'AO3 note');
      expect(row[kExportHeaders.indexOf('Bookmarked on')].text, '2026-03-04');
      expect(row[kExportHeaders.indexOf('Private bookmark')].text, 'Yes');
      expect(row[kExportHeaders.indexOf('Recommended')].text, 'Yes');
    });

    testWidgets('the conflict screen lets me use AO3\'s bookmark note',
        (WidgetTester tester) async {
      final int id = await library.workDao.insert(const Work(
        title: 'A Conflict Work',
        bookmarkNotes: 'my edited note',
        bookmarkNotesAo3: 'AO3 old note',
        tags: <Tag>[
          Tag(name: 'my tag', kind: TagKind.bookmark),
        ],
      ));
      final int keepId = await library.workDao.insert(const Work(
        title: 'A Keep Mine Note Work',
        bookmarkNotes: 'keep my note',
        bookmarkNotesAo3: 'AO3 old other note',
      ));
      final BookmarkConflictDao dao = BookmarkConflictDao(library.database);
      await dao.save(BookmarkConflict(
        workId: id,
        field: BookmarkConflict.notesField,
        mine: 'my edited note',
        theirs: 'AO3 new note',
      ));
      await dao.save(BookmarkConflict(
        workId: keepId,
        field: BookmarkConflict.notesField,
        mine: 'keep my note',
        theirs: 'AO3 other note',
      ));
      final ThemeController themes = ThemeController(library.settings);
      await themes.load();
      final ValueNotifier<int> revision = ValueNotifier<int>(0);
      addTearDown(revision.dispose);

      await tester.pumpWidget(testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        home: const BookmarkConflictScreen(),
      ));
      await settleAsync(tester, rounds: 10);

      expect(find.text('A Conflict Work'), findsOneWidget);
      expect(find.textContaining('my edited note'), findsOneWidget);
      expect(find.textContaining('AO3 new note'), findsOneWidget);

      await tester.tap(find.byKey(
          ValueKey<String>('keep-theirs-$id-${BookmarkConflict.notesField}')));
      await settleAsync(tester, rounds: 10);

      final Work? after = await library.workDao.findById(id);
      expect(after?.bookmarkNotes, 'AO3 new note');
      expect(after?.bookmarkNotesAo3, 'AO3 new note');

      await tester.tap(find.byKey(ValueKey<String>(
          'keep-mine-$keepId-${BookmarkConflict.notesField}')));
      await settleAsync(tester, rounds: 10);
      final Work? kept = await library.workDao.findById(keepId);
      expect(kept?.bookmarkNotes, 'keep my note');
      expect(kept?.bookmarkNotesAo3, 'AO3 other note');
      expect(await dao.count(), 0);
    });

    testWidgets('the conflict screen keeps my tags or uses AO3 tags',
        (WidgetTester tester) async {
      final int keepId = await library.workDao.insert(Work(
        title: 'Keep My Tags',
        readingStatus: ReadingStatus.dropped,
        bookmarkTagsAo3: BookmarkMapper.encodeTagNames(<String>['old tag']),
        tags: const <Tag>[
          Tag(name: 'Fluff', kind: TagKind.freeform),
          Tag(name: 'my tag', kind: TagKind.bookmark),
        ],
      ));
      final int useId = await library.workDao.insert(Work(
        title: 'Use AO3 Tags',
        bookmarkTagsAo3: BookmarkMapper.encodeTagNames(<String>['old tag']),
        tags: const <Tag>[
          Tag(name: 'Fluff', kind: TagKind.freeform),
          Tag(name: 'my other tag', kind: TagKind.bookmark),
        ],
      ));
      final BookmarkConflictDao dao = BookmarkConflictDao(library.database);
      await dao.save(BookmarkConflict(
        workId: keepId,
        field: BookmarkConflict.tagsField,
        mine: BookmarkMapper.encodeTagNames(<String>['my tag']),
        theirs: BookmarkMapper.encodeTagNames(<String>['AO3 tag']),
      ));
      await dao.save(BookmarkConflict(
        workId: useId,
        field: BookmarkConflict.tagsField,
        mine: BookmarkMapper.encodeTagNames(<String>['my other tag']),
        theirs:
            BookmarkMapper.encodeTagNames(<String>['AO3 other tag', 'Reading']),
      ));
      final ThemeController themes = ThemeController(library.settings);
      await themes.load();
      final ValueNotifier<int> revision = ValueNotifier<int>(0);
      addTearDown(revision.dispose);

      await tester.pumpWidget(testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        home: const BookmarkConflictScreen(),
      ));
      await settleAsync(tester, rounds: 10);

      await tester.tap(find.byKey(
          ValueKey<String>('keep-mine-$keepId-${BookmarkConflict.tagsField}')));
      await settleAsync(tester, rounds: 10);
      final Work? kept = await library.workDao.findById(keepId);
      expect(kept?.bookmarkTags.map((Tag t) => t.name), <String>['my tag']);
      expect(kept?.readingStatus, ReadingStatus.dropped,
          reason: 'keeping my tags keeps my reading status');
      expect(
        kept?.workTags.map((Tag t) => t.name),
        contains('Fluff'),
      );
      expect(kept?.bookmarkTagsAo3,
          BookmarkMapper.encodeTagNames(<String>['AO3 tag']));

      await tester.tap(find.byKey(ValueKey<String>(
          'keep-theirs-$useId-${BookmarkConflict.tagsField}')));
      await settleAsync(tester, rounds: 10);
      final Work? used = await library.workDao.findById(useId);
      expect(used?.bookmarkTags.map((Tag t) => t.name),
          <String>['AO3 other tag', 'Reading']);
      expect(used?.readingStatus, ReadingStatus.reading,
          reason: 'using AO3 tags uses the status named by those tags');
      expect(used?.workTags.map((Tag t) => t.name), contains('Fluff'));
      expect(used?.bookmarkTagsAo3,
          BookmarkMapper.encodeTagNames(<String>['AO3 other tag', 'Reading']));
      expect(await dao.count(), 0);
    });
  });
}
