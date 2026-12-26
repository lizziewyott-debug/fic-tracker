/// Tests for the AO3 sync engine. No network: a fake page source serves
/// made-up AO3 pages, and every test uses a real SQLite file in a temp folder.
library;

import 'dart:async';
import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:path/path.dart' as p;

import 'test_support.dart';

/// Serves made-up pages by address. Any page it does not know is "not found".
class FakeSource implements Ao3PageSource {
  FakeSource(this.pages);

  final Map<String, String> pages;
  final List<Uri> requested = <Uri>[];
  Completer<void>? gate;
  Completer<void>? workGate;
  bool askForSignIn = false;
  Object? failWith;

  @override
  Future<String> page(Uri uri) async {
    requested.add(uri);
    final Completer<void>? wait = gate;
    if (wait != null) {
      await wait.future;
    }
    final Completer<void>? works = workGate;
    if (works != null && uri.path.contains('/works/')) {
      await works.future;
    }
    if (askForSignIn) {
      throw const Ao3NeedsSignIn();
    }
    final Object? failure = failWith;
    if (failure != null) {
      throw failure;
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
}

class FakeSessionStore implements SessionStore {
  FakeSessionStore({this.session});

  Ao3Session? session;

  @override
  Future<Ao3Session?> load() async => session;

  @override
  Future<void> save(Ao3Session value) async => session = value;

  @override
  Future<void> clear() async => session = null;
}

String pagination({int page = 1, int totalPages = 1}) {
  final StringBuffer buffer = StringBuffer('<div class="pagination">');
  for (int i = 1; i <= totalPages; i++) {
    buffer.write('<a href="?page=$i">$i</a>');
  }
  buffer.write('</div>');
  return buffer.toString();
}

String bookmarkListPage(
  List<String> bookmarks, {
  int page = 1,
  int totalPages = 1,
}) {
  return '''
<html><body>
<div class="bookmarks-index">
<ol class="bookmark index group">${bookmarks.join()}</ol>
${pagination(page: page, totalPages: totalPages)}
</div>
</body></html>''';
}

String bookmarkItem({
  String id = '101',
  String title = 'A Test Work',
  String author = 'tester',
  String words = '1,234',
  int posted = 1,
  int total = 1,
  String status = 'Complete Work',
  String updated = '2026-03-01',
  List<String> bookmarkTags = const <String>[],
  String? note,
}) {
  final String tags = bookmarkTags
      .map((String tag) => '<li><a class="tag">$tag</a></li>')
      .join();
  return '''
<li class="bookmark blurb group" id="bookmark_$id">
  <div class="header">
    <h4 class="heading"><a href="/works/$id">$title</a> by
      <a rel="author" href="/users/$author">$author</a></h4>
    <h5 class="fandoms"><a class="tag">Some Fandom</a></h5>
    <ul class="tags commas">
      <li class="relationships"><a class="tag">Alex/Blake</a></li>
      <li class="freeform"><a class="tag">Fluff</a></li>
    </ul>
    <dl class="stats">
      <dd class="words">$words</dd>
      <dd class="chapters">$posted/$total</dd>
      <dd class="status">$status</dd>
    </dl>
    <p class="datetime">$updated</p>
  </div>
  <blockquote class="summary"><p class="userstuff">A made-up summary.</p></blockquote>
  <div class="user module">
    <ul class="tags commas">$tags</ul>
    ${note == null ? '' : '<blockquote class="userstuff"><p>$note</p></blockquote>'}
  </div>
</li>''';
}

String workPage({
  String id = '101',
  String title = 'A Test Work',
  int posted = 1,
  int total = 1,
  String status = 'Complete Work',
  String updated = '2026-03-01',
}) {
  return '''
<html><body>
<div class="work">
  <h2 class="title">$title</h2>
  <h3 class="byline"><a rel="author" href="/users/tester">tester</a></h3>
  <dl class="work meta group">
    <dd class="rating tags"><a class="tag">Teen And Up Audiences</a></dd>
    <dd class="warning tags"><a class="tag">No Archive Warnings Apply</a></dd>
    <dd class="fandom tags"><a class="tag">Some Fandom</a></dd>
    <dd class="relationship tags"><a class="tag">Alex/Blake</a></dd>
    <dd class="character tags"><a class="tag">Alex</a></dd>
    <dd class="freeform tags"><a class="tag">Fluff</a></dd>
    <dd class="language">English</dd>
    <dd class="words">1,234</dd>
    <dd class="chapters">$posted/$total</dd>
    <dd class="status">$status</dd>
    <dt>Updated:</dt><dd>$updated</dd>
    <dd class="series"><a href="/series/77">My Made-up Series</a> Part 2</dd>
  </dl>
  <div class="summary module"><blockquote class="userstuff">
    <p>A made-up summary.</p>
  </blockquote></div>
</div>
</body></html>''';
}

String historyPage(List<String> entries, {int page = 1, int totalPages = 1}) {
  return '''
<html><body>
<ol class="reading">${entries.join()}</ol>
${pagination(page: page, totalPages: totalPages)}
</body></html>''';
}

String historyItem({
  String id = '101',
  String title = 'A Test Work',
  int chapter = 3,
}) {
  return '''
<li class="work blurb group" id="work_$id">
  <h4 class="heading"><a href="/works/$id">$title</a></h4>
  <div class="chapter">Chapter $chapter</div>
  <p class="datetime">Last visited 04 Mar 2026</p>
</li>''';
}

/// Two and a half small pages of bookmarks and their work pages.
Map<String, String> standardPages({
  int firstChapterCount = 1,
  bool includeSecondPage = true,
}) {
  final Map<String, String> pages = <String, String>{
    Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
      <String>[
        bookmarkItem(posted: firstChapterCount, total: 5),
        bookmarkItem(
          id: '102',
          title: 'Second Work',
          posted: 2,
          total: 2,
          bookmarkTags: <String>['comfort read'],
          note: 'My own note from AO3.',
        ),
      ],
      page: 1,
      totalPages: includeSecondPage ? 2 : 1,
    ),
    Ao3Urls.workPage('101').toString(): workPage(
      posted: firstChapterCount,
      total: 5,
      status: 'Work in Progress',
    ),
    Ao3Urls.workPage('102').toString(): workPage(
      id: '102',
      title: 'Second Work',
      posted: 2,
      total: 2,
    ),
  };
  if (includeSecondPage) {
    pages[Ao3Urls.bookmarkPage('tester', 2).toString()] = bookmarkListPage(
      <String>[bookmarkItem(id: '103', title: 'Third Work')],
      page: 2,
      totalPages: 2,
    );
    pages[Ao3Urls.workPage('103').toString()] = workPage(
      id: '103',
      title: 'Third Work',
    );
  }
  return pages;
}

void main() {
  late TestLibrary library;
  late SyncDao syncDao;
  late FakeSource source;
  late FakeSessionStore session;
  late SyncService service;

  Future<void> openWith(Map<String, String> pages) async {
    library = await TestLibrary.open();
    syncDao = SyncDao(library.database);
    source = FakeSource(pages);
    session = FakeSessionStore(
      session: const Ao3Session(cookie: 'session=abc', username: 'tester'),
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: syncDao,
      settings: library.settings,
    );
  }

  tearDown(() async {
    await library.dispose();
  });

  test('a browser check changes nothing in the library', () async {
    await openWith(standardPages());
    await service.importAll();
    final List<Work> before = await library.workDao.list(const WorkQuery());
    expect(before, isNotEmpty);

    source.failWith = const Ao3Challenge('bookmarks');
    final SyncOutcome outcome = await service.syncNow(full: true);

    expect(outcome.error, isNotNull);
    expect(outcome.error, contains('browser check'));
    final List<Work> after = await library.workDao.list(const WorkQuery());
    expect(after.length, before.length);
    expect(after.any((Work work) => work.isDeletedOnAo3), isFalse,
        reason: 'a block must never flag a fic');
  });

  test('a work flagged as removed comes back when AO3 shows it', () async {
    await openWith(standardPages());
    await service.importAll();
    final List<Work> works = await library.workDao.list(const WorkQuery());
    expect(works, isNotEmpty);
    final Work flagged = works.first;
    await library.workDao.updateFields(
      flagged.id!,
      <String, Object?>{'is_deleted_on_ao3': 1},
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, isNull);
    final Work after = (await library.workDao.findById(flagged.id!))!;
    expect(after.isDeletedOnAo3, isFalse,
        reason: 'AO3 showed the work, so the removed flag must be cleared');
  });

  test('a backup that fails stops the sync before it writes', () async {
    await openWith(standardPages());
    // A plain file where the backup folder should be makes the backup fail.
    final File blocker = File(p.join(library.directory.path, 'not_a_folder'));
    await blocker.writeAsString('blocked');
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(blocker.path, 'backups')),
    );
    service = SyncService(
      source: source,
      sessionStore: session,
      workDao: library.workDao,
      syncDao: syncDao,
      settings: library.settings,
      backupService: backups,
    );

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.stopped, isTrue);
    expect(outcome.message, contains('backup'));
    expect(await library.workDao.list(const WorkQuery()), isEmpty,
        reason: 'nothing may be written without a backup');
  });

  test('a work AO3 no longer shows does not come first again', () async {
    // The bookmark page is there, but the work page is not: AO3 has removed it.
    await openWith(<String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[bookmarkItem()],
      ),
    });

    await service.importAll();

    final Work? work = await library.workDao.findByAo3Id('101');
    expect(work?.isDeletedOnAo3, isTrue);
    expect(work?.ao3FetchedAt, isNotNull,
        reason: 'the page was read, so this work must go to the back of the '
            'queue and never block a live work');
  });

  test('a work page the app cannot read does not come first again', () async {
    // An adult-content warning page cannot be read as a work, so it is neither
    // removed nor updated. It must still leave the head of the queue.
    const String warning = '<html><body>'
        '<h2 class="landmark heading">This work could have adult content. '
        'If you proceed, you have agreed that you are willing to see such '
        'content.</h2>'
        '<p><a href="/works/101?view_adult=true">Proceed</a></p>'
        '</body></html>';
    await openWith(<String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString():
          bookmarkListPage(<String>[bookmarkItem()]),
      Ao3Urls.workPage('101').toString(): warning,
    });

    await service.importAll();

    final Work? work = await library.workDao.findByAo3Id('101');
    expect(work, isNotNull);
    expect(work!.isDeletedOnAo3, isFalse,
        reason: 'a page the app cannot read is not proof that AO3 removed it');
    expect(work.ao3FetchedAt, isNotNull,
        reason: 'the page was asked for, so this work must go to the back of '
            'the queue instead of using a request on every sync');
  });

  test('a tap while a sync runs says it is already running', () async {
    await openWith(standardPages());
    final Completer<void> gate = Completer<void>();
    source.gate = gate;

    final Future<SyncOutcome> first = service.importAll();
    await Future<void>.delayed(Duration.zero);
    final SyncOutcome second = await service.importAll();

    expect(second.error, contains('already running'));
    expect(second.worksNew, 0, reason: 'the second tap did no work');

    gate.complete();
    source.gate = null;
    final SyncOutcome finished = await first;
    expect(finished.error, isNull);
    expect(finished.worksNew, 3);
  });

  test('a field I corrected by hand stays through a sync', () async {
    await openWith(standardPages());
    await service.importAll();
    final Work work = (await library.workDao.findByAo3Id('101'))!;
    await library.workDao.update(work.copyWith(
      title: 'My own title',
      localOverrides: <String>{'title'},
    ));

    // AO3 still says "A Test Work"; my title must win.
    await service.importAll();

    final Work after = (await library.workDao.findByAo3Id('101'))!;
    expect(after.title, 'My own title');
    expect(after.localOverrides, contains('title'));
  });

  test('a first import adds every bookmark, with authors and tags', () async {
    await openWith(standardPages());

    final SyncOutcome outcome = await service.importAll();

    expect(outcome.error, isNull);
    expect(outcome.worksNew, 3);
    expect(await library.workDao.totalCount(), 3);
    final Work? first = await library.workDao.findByAo3Id('101');
    expect(first, isNotNull);
    expect(first!.title, 'A Test Work');
    expect(first.authorLine, 'tester');
    expect(first.fandoms.map((dynamic t) => t.name), contains('Some Fandom'));
    expect(first.bookmarkTags.map((dynamic t) => t.name), isEmpty);
    final Work? second = await library.workDao.findByAo3Id('102');
    expect(second!.bookmarkTags.map((dynamic t) => t.name),
        contains('comfort read'));
    expect(second.bookmarkNotes, 'My own note from AO3.');
    expect(second.notes, isNull, reason: 'AO3 note is not my own note');
  });

  test('a second import adds nothing new', () async {
    await openWith(standardPages());
    await service.importAll();

    final SyncOutcome again = await service.importAll();

    expect(again.worksNew, 0);
    expect(await library.workDao.totalCount(), 3);
  });

  test('my notes and reading status survive a sync', () async {
    await openWith(standardPages());
    await service.importAll();
    final Work first = (await library.workDao.findByAo3Id('101'))!;
    await library.workDao.updateFields(first.id!, <String, Object?>{
      'notes': 'My own note.',
      'reading_status': ReadingStatus.reading.dbValue,
      'personal_rating': 5,
    });

    await service.importAll();

    final Work after = (await library.workDao.findByAo3Id('101'))!;
    expect(after.notes, 'My own note.');
    expect(after.readingStatus, ReadingStatus.reading);
    expect(after.personalRating, 5);
  });

  test('AO3 bookmark tags set the reading status on import and sync', () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(id: '101', bookmarkTags: <String>['Reading']),
          bookmarkItem(
            id: '102',
            title: 'Second Work',
            bookmarkTags: <String>['Reread'],
          ),
          bookmarkItem(id: '103', title: 'Third Work'),
        ],
      ),
      Ao3Urls.workPage('101').toString():
          workPage(posted: 1, total: 5, status: 'Work in Progress'),
      Ao3Urls.workPage('102').toString():
          workPage(id: '102', title: 'Second Work'),
      Ao3Urls.workPage('103').toString():
          workPage(id: '103', title: 'Third Work'),
    };
    await openWith(pages);

    await service.importAll();

    expect((await library.workDao.findByAo3Id('101'))!.readingStatus,
        ReadingStatus.reading);
    expect((await library.workDao.findByAo3Id('102'))!.readingStatus,
        ReadingStatus.rereading);
    expect((await library.workDao.findByAo3Id('103'))!.readingStatus,
        ReadingStatus.pending);

    // I set work 101 to Dropped in the app. AO3 still has the Reading tag.
    final Work before = (await library.workDao.findByAo3Id('101'))!;
    await library.workDao.updateFields(
      before.id!,
      <String, Object?>{'reading_status': ReadingStatus.dropped.dbValue},
    );
    expect((await library.workDao.findByAo3Id('101'))!.readingStatus,
        ReadingStatus.dropped);

    await service.syncNow();

    expect((await library.workDao.findByAo3Id('101'))!.readingStatus,
        ReadingStatus.reading,
        reason: 'the AO3 bookmark tag is the source of truth');

    // AO3 changes the bookmark tag from Reading to Read.
    pages[Ao3Urls.bookmarkPage('tester', 1).toString()] = bookmarkListPage(
      <String>[
        bookmarkItem(id: '101', bookmarkTags: <String>['Read']),
        bookmarkItem(
          id: '102',
          title: 'Second Work',
          bookmarkTags: <String>['Reread'],
        ),
        bookmarkItem(id: '103', title: 'Third Work'),
      ],
    );
    await service.syncNow();
    expect((await library.workDao.findByAo3Id('101'))!.readingStatus,
        ReadingStatus.read);
  });

  test('a sync offers untagged fics for a status choice until answered',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(id: '101', bookmarkTags: <String>['Reading']),
          bookmarkItem(id: '102', title: 'Second Work'),
          bookmarkItem(
              id: '103', title: 'Third Work', bookmarkTags: <String>['Reread']),
        ],
      ),
      Ao3Urls.workPage('101').toString():
          workPage(posted: 1, total: 5, status: 'Work in Progress'),
      Ao3Urls.workPage('102').toString():
          workPage(id: '102', title: 'Second Work'),
      Ao3Urls.workPage('103').toString():
          workPage(id: '103', title: 'Third Work'),
    };
    await openWith(pages);
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    final SyncOutcome first = await service.importAll();

    final Work untagged = (await library.workDao.findByAo3Id('102'))!;
    expect(untagged.readingStatus, ReadingStatus.pending);
    expect(first.untaggedWorkIds, <int>[untagged.id!]);
    expect(offered?.untaggedWorkIds, first.untaggedWorkIds);

    // A fic still Pending is offered again after each sync.
    offered = null;
    final SyncOutcome second = await service.syncNow();
    expect(second.untaggedWorkIds, <int>[untagged.id!]);
    expect(offered?.untaggedWorkIds, second.untaggedWorkIds);

    // When I keep Pending, the fic stays Pending and is not offered again.
    await StatusChoiceStore(library.settings).remember(<int>[untagged.id!]);
    offered = null;
    final SyncOutcome third = await service.syncNow();
    expect(third.untaggedWorkIds, isEmpty);
    expect(offered, isNull);
    expect((await library.workDao.findById(untagged.id!))!.readingStatus,
        ReadingStatus.pending);

    // A status chosen in the app is kept, and the fic is not offered again.
    await library.workDao.setReadingStatus(untagged.id!, ReadingStatus.reading);
    offered = null;
    final SyncOutcome fourth = await service.syncNow();
    expect(fourth.untaggedWorkIds, isEmpty);
    expect(offered, isNull);
    expect((await library.workDao.findById(untagged.id!))!.readingStatus,
        ReadingStatus.reading);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a by-hand Unread or Pending choice is kept and not offered again',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[bookmarkItem(id: '102', title: 'Second Work')],
      ),
      Ao3Urls.workPage('102').toString():
          workPage(id: '102', title: 'Second Work'),
    };
    await openWith(pages);
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    await service.importAll();
    final Work work = (await library.workDao.findByAo3Id('102'))!;
    expect(work.readingStatus, ReadingStatus.pending);
    expect(offered?.untaggedWorkIds, <int>[work.id!]);

    // Pending set by hand is my choice.
    await rememberManualChoice(library.settings, <int>[work.id!]);
    offered = null;
    await service.syncNow();
    expect((await library.workDao.findById(work.id!))!.readingStatus,
        ReadingStatus.pending);
    expect(offered, isNull);

    // Unread set by hand is kept, not changed to Pending, and not offered.
    await library.workDao.setReadingStatus(work.id!, ReadingStatus.unread);
    await rememberManualChoice(library.settings, <int>[work.id!]);
    offered = null;
    final SyncOutcome third = await service.syncNow();
    expect((await library.workDao.findById(work.id!))!.readingStatus,
        ReadingStatus.unread);
    expect(third.untaggedWorkIds, isEmpty);
    expect(offered, isNull);
  });

  test(
      'an older untagged work that lost its AO3 status tag becomes Pending and is offered',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(id: '101', bookmarkTags: <String>['Reading']),
        ],
      ),
      Ao3Urls.workPage('101').toString():
          workPage(posted: 1, total: 5, status: 'Work in Progress'),
    };
    await openWith(pages);
    await service.importAll();
    final Work before = (await library.workDao.findByAo3Id('101'))!;
    expect(before.readingStatus, ReadingStatus.reading);

    // AO3 removes the status tag, keeping another bookmark tag.
    pages[Ao3Urls.bookmarkPage('tester', 1).toString()] = bookmarkListPage(
      <String>[
        bookmarkItem(id: '101', bookmarkTags: <String>['comfort read']),
      ],
    );
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    final SyncOutcome outcome = await service.syncNow();

    final Work after = (await library.workDao.findByAo3Id('101'))!;
    expect(after.readingStatus, ReadingStatus.pending);
    expect(outcome.untaggedWorkIds, contains(after.id));
    expect(offered?.untaggedWorkIds, contains(after.id));
  });

  test(
      'a status set by hand survives a removed AO3 status tag and is not offered',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(id: '101', bookmarkTags: <String>['Reading']),
        ],
      ),
      Ao3Urls.workPage('101').toString():
          workPage(posted: 1, total: 5, status: 'Work in Progress'),
    };
    await openWith(pages);
    await service.importAll();
    final Work work = (await library.workDao.findByAo3Id('101'))!;
    await library.workDao.setReadingStatus(work.id!, ReadingStatus.reading);
    await rememberManualChoice(library.settings, <int>[work.id!]);

    pages[Ao3Urls.bookmarkPage('tester', 1).toString()] = bookmarkListPage(
      <String>[
        bookmarkItem(id: '101', bookmarkTags: <String>['comfort read']),
      ],
    );
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    await service.syncNow();

    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.readingStatus, ReadingStatus.reading);
    expect(offered, isNull);
  });

  test('an older Marked for Later work becomes Pending and is offered',
      () async {
    await openWith(<String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(
            id: '102',
            title: 'Second Work',
            bookmarkTags: <String>['Marked for Later'],
          ),
        ],
      ),
      Ao3Urls.workPage('102').toString():
          workPage(id: '102', title: 'Second Work'),
    });
    final int older = await library.workDao.insert(const Work(
      title: 'Second Work',
      ao3Id: '102',
      readingStatus: ReadingStatus.toBeRead,
      isMarkedForLater: true,
      importSource: WorkSources.ao3Import,
    ));
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    await service.syncNow();

    expect((await library.workDao.findById(older))!.readingStatus,
        ReadingStatus.pending);
    expect(offered?.untaggedWorkIds, contains(older));

    // To Be Read set by hand is kept and not offered.
    await library.workDao.setReadingStatus(older, ReadingStatus.toBeRead);
    await rememberManualChoice(library.settings, <int>[older]);
    offered = null;
    await service.syncNow();
    expect((await library.workDao.findById(older))!.readingStatus,
        ReadingStatus.toBeRead);
    expect(offered, isNull);
  });

  test('a short sync still offers Pending fics it did not read', () async {
    await openWith(<String, String>{
      Ao3Urls.bookmarkPage('tester', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(id: '101', bookmarkTags: <String>['Reading']),
        ],
      ),
      Ao3Urls.workPage('101').toString():
          workPage(posted: 1, total: 5, status: 'Work in Progress'),
      Ao3Urls.workPage('555').toString():
          workPage(id: '555', title: 'Older Pending Work'),
    });
    final int older = await library.workDao.insert(const Work(
      title: 'Older Pending Work',
      ao3Id: '555',
      readingStatus: ReadingStatus.pending,
      importSource: WorkSources.ao3Import,
    ));
    expect((await library.workDao.findById(older))!.readingStatus,
        ReadingStatus.pending);
    expect(
        await library.workDao.idsFor(
            const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.pending})),
        contains(older));
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    final SyncOutcome outcome = await service.syncNow();

    expect(outcome.error, isNull);
    expect(outcome.needsSignIn, isFalse);
    expect(outcome.stopped, isFalse);
    expect(outcome.paused, isFalse);
    expect(outcome.untaggedWorkIds, isEmpty);
    expect(offered?.untaggedWorkIds, contains(older));
  });

  test('a pause offers a status choice for fics read so far', () async {
    await openWith(standardPages(includeSecondPage: false));
    final List<SyncOutcome> offered = <SyncOutcome>[];
    service.onStatusChoice = (SyncOutcome outcome) => offered.add(outcome);
    final Completer<void> gate = Completer<void>();
    source.workGate = gate;

    final Future<SyncOutcome> running = service.importAll();
    final Stopwatch clock = Stopwatch()..start();
    while (!source.requested.any((Uri uri) => uri.path.contains('/works/')) &&
        clock.elapsed < const Duration(seconds: 20)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    service.pause();
    final Stopwatch offerClock = Stopwatch()..start();
    while (
        offered.isEmpty && offerClock.elapsed < const Duration(seconds: 20)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(offered, isNotEmpty);
    expect(offered.first.paused, isTrue);
    expect(offered.first.untaggedWorkIds, isNotEmpty);

    gate.complete();
    service.resume();
    await running;
  });

  test('a public bookmark import offers no status choice', () async {
    await openWith(<String, String>{
      Ao3Urls.bookmarkPage('someone_else', 1).toString(): bookmarkListPage(
        <String>[
          bookmarkItem(
            id: '201',
            title: 'Their Work',
            author: 'someone_else',
          ),
        ],
      ),
    });
    SyncOutcome? offered;
    service.onStatusChoice = (SyncOutcome outcome) => offered = outcome;

    final SyncOutcome outcome =
        await service.importPublicBookmarks('someone_else');

    expect(outcome.error, isNull);
    expect(outcome.untaggedWorkIds, isEmpty);
    expect(offered, isNull);
    final Work work = (await library.workDao.findByAo3Id('201'))!;
    expect(work.importSource, WorkSources.ao3Public);
  });

  test('a new chapter makes a notice and moves the work on', () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages);
    await service.importAll();
    final Work before = (await library.workDao.findByAo3Id('101'))!;
    expect(before.chaptersPosted, 1);

    // AO3 now shows chapter 4.
    pages[Ao3Urls.bookmarkPage('tester', 1).toString()] = bookmarkListPage(
      <String>[bookmarkItem(posted: 4, total: 5), bookmarkItem(id: '102')],
      page: 1,
      totalPages: 1,
    );
    pages[Ao3Urls.workPage('101').toString()] =
        workPage(posted: 4, total: 5, status: 'Work in Progress');

    final SyncOutcome outcome = await service.syncNow();

    final Work after = (await library.workDao.findByAo3Id('101'))!;
    expect(after.chaptersPosted, 4);
    expect(outcome.noticesMade, greaterThanOrEqualTo(1));
    final List<Notice> notices = await service.notices();
    expect(
      notices.any((Notice n) => n.kind == NoticeKind.newChapter),
      isTrue,
    );
  });

  test('a work AO3 removed is flagged, never deleted', () async {
    final Map<String, String> pages = standardPages(includeSecondPage: false);
    await openWith(pages);
    await service.importAll();
    final int total = await library.workDao.totalCount();
    // AO3 no longer has work 101.
    pages.remove(Ao3Urls.workPage('101').toString());

    final SyncOutcome outcome = await service.syncNow(full: true);

    expect(await library.workDao.totalCount(), total);
    final Work flagged = (await library.workDao.findByAo3Id('101'))!;
    expect(flagged.isDeletedOnAo3, isTrue);
    expect(outcome.worksFlagged, greaterThanOrEqualTo(1));
  });

  test('cancel stops the run and keeps what was saved', () async {
    await openWith(standardPages());
    final Completer<void> gate = Completer<void>();
    source.gate = gate;

    final Future<SyncOutcome> running = service.importAll();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    service.cancel();
    gate.complete();
    final SyncOutcome outcome = await running;

    expect(outcome.stopped, isTrue);
    expect(service.isRunning, isFalse);
  });

  test('AO3 asking for a sign-in ends the run with a clear reason', () async {
    await openWith(<String, String>{});
    source.askForSignIn = true;

    final SyncOutcome outcome = await service.syncNow();

    expect(outcome.needsSignIn, isTrue);
    expect(outcome.summary, contains('sign-in'));
  });

  test('history import never marks a work as Read', () async {
    final Map<String, String> pages = standardPages(includeSecondPage: false);
    pages[Ao3Urls.historyPage('tester', 1).toString()] = historyPage(
      <String>[historyItem(chapter: 5)],
    );
    await openWith(pages);
    await service.importAll();
    final Work before = (await library.workDao.findByAo3Id('101'))!;
    expect(before.readingStatus, ReadingStatus.pending);

    final SyncOutcome outcome = await service.importHistory();

    final Work after = (await library.workDao.findByAo3Id('101'))!;
    expect(after.readingStatus, ReadingStatus.pending);
    expect(after.currentChapter, 5);
    expect(outcome.message, contains('No reading status was changed'));
  });

  test('history turned off in the account is reported, nothing is written',
      () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.historyPage('tester', 1).toString():
          '<html><body><p>You have turned off your history.</p></body></html>',
    };
    await openWith(pages);

    final SyncOutcome outcome = await service.importHistory();

    expect(outcome.message, contains('turned off'));
    expect(await library.workDao.totalCount(), 0);
  });

  test('add by link puts a work in To Be Read', () async {
    final Map<String, String> pages = <String, String>{
      Ao3Urls.workPage('555').toString():
          workPage(id: '555', title: 'Linked Work'),
    };
    await openWith(pages);

    final Work? added =
        await service.addByLink('https://archiveofourown.org/works/555');

    expect(added, isNotNull);
    expect(added!.title, 'Linked Work');
    expect(added.readingStatus, ReadingStatus.toBeRead);
    final Work? again =
        await service.addByLink('https://archiveofourown.org/works/555');
    expect(again!.id, added.id);
    expect(await library.workDao.totalCount(), 1);
  });

  test('a link that is not AO3 is refused without a request', () async {
    await openWith(<String, String>{});

    final Work? added = await service.addByLink('https://example.com/story');

    expect(added, isNull);
    expect(source.requested, isEmpty);
  });

  test('a routine sync stops at the first page with nothing new', () async {
    final Map<String, String> pages = standardPages();
    await openWith(pages);
    await service.importAll();
    source.requested.clear();

    await service.syncNow();

    final Iterable<Uri> listPages =
        source.requested.where((Uri uri) => uri.path.contains('/bookmarks'));
    expect(listPages.length, 1);
  });

  test('a new work by a followed author makes a notice', () async {
    final Map<String, String> pages = standardPages(includeSecondPage: false);
    pages[Ao3Urls.authorWorksPage('tester').toString()] = '''
<html><body><ol class="work index group">
  <li><h4 class="heading"><a href="/works/101">A Test Work</a></h4></li>
  <li><h4 class="heading"><a href="/works/999">A New Work</a></h4></li>
</ol></body></html>''';
    await openWith(pages);
    await service.importAll();
    final Work work = (await library.workDao.findByAo3Id('101'))!;
    final int authorId = work.authors.first.id!;
    await service.setAuthorFollowed(authorId, true);

    final SyncOutcome outcome = await service.checkFollowedAuthors();

    expect(outcome.pagesRead, 1);
    final List<Notice> notices = await service.notices();
    expect(
      notices.any((Notice n) => n.kind == NoticeKind.newWorkByAuthor),
      isTrue,
    );
  });

  test('each run is written to the sync log', () async {
    await openWith(standardPages());

    await service.importAll();

    final List<SyncRunRecord> runs = await service.recentRuns();
    expect(runs, isNotEmpty);
    expect(runs.first.kind, SyncKind.importAll);
    expect(runs.first.state, 'done');
    expect(runs.first.worksNew, 3);
  });

  test('sync settings are kept and can be changed', () async {
    await openWith(standardPages());
    await service.loadSettings();
    expect(service.settings.everyHours, 24);

    await service.saveSettings(
      const SyncSettings(everyHours: 6, notices: false),
    );
    await service.loadSettings();

    expect(service.settings.everyHours, 6);
    expect(service.settings.notices, isFalse);
  });

  test('pause waits and resume carries on', () async {
    await openWith(standardPages());
    final Completer<void> gate = Completer<void>();
    source.gate = gate;

    final Future<SyncOutcome> running = service.importAll();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    service.pause();
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(service.isPaused, isTrue);
    service.resume();
    final SyncOutcome outcome = await running;

    expect(outcome.isSuccess || outcome.paused, isTrue);
    expect(service.isRunning, isFalse);
  });
}
