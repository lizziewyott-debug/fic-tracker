/// Tests for adding a chosen status as a tag on the original AO3 bookmark.
///
/// No network and no account: a fake AO3 reader and a real SQLite file in a
/// temp folder.
library;

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/sync/bookmark_mapper.dart';
import 'package:fic_tracker/core/sync/status_tag_saver.dart';
import 'package:fic_tracker/core/tags/tag_edit_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

class _FakeSource implements Ao3PageSource, Ao3FormPoster {
  _FakeSource({Map<String, String>? tagsByBookmark})
      : tagsByBookmark = tagsByBookmark ?? <String, String>{};

  final Map<String, String> tagsByBookmark;
  final List<Uri> reads = <Uri>[];
  final List<(Uri, Map<String, String>)> posts = <(Uri, Map<String, String>)>[];
  Object? pageError;
  Object? postError;

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
    final Object? error = pageError;
    if (error != null) {
      throw error;
    }
    final List<String> parts = uri.pathSegments;
    final String id = parts.length >= 2 ? parts[1] : '9001';
    final String tags = tagsByBookmark[id] ?? '';
    return '<html><body>'
        '<form class="bookmark edit" action="/bookmarks/$id" method="post">'
        '<input type="hidden" name="_method" value="put">'
        '<input type="hidden" name="authenticity_token" value="token-abc">'
        '<input type="text" name="bookmark[tag_string]" value="$tags">'
        '<textarea name="bookmark[bookmarker_notes]">my note</textarea>'
        '<input type="text" name="bookmark[collection_names]" value="Cozy">'
        '<input type="checkbox" name="bookmark[private]" value="1" checked>'
        '</form></body></html>';
  }

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => page(uri);

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not download files.');

  @override
  Future<String> postForm(Uri uri, Map<String, String> fields) async {
    posts.add((uri, fields));
    final Object? error = postError;
    if (error != null) {
      throw error;
    }
    return '<html><body><a href="/users/logout">Log Out</a></body></html>';
  }
}

void main() {
  late TestLibrary library;
  late TagEditStore store;
  late ActivityLog log;

  setUp(() async {
    library = await TestLibrary.open();
    store = TagEditStore.fromAppDatabase(library.database);
    log = ActivityLog(rootFolder: library.directory.path);
  });

  tearDown(() async {
    await library.dispose();
  });

  Future<Work> insertWork({
    String bookmarkId = '9001',
    String? importSource,
    List<String> tags = const <String>['comfort read'],
  }) async {
    final int id = await library.workDao.insert(Work(
      title: 'The Lantern Keeper',
      ao3Id: '1234567',
      bookmarkId: bookmarkId,
      importSource: importSource,
      tags: <Tag>[
        for (int i = 0; i < tags.length; i++)
          Tag(name: tags[i], kind: TagKind.bookmark, position: i),
      ],
    ));
    return (await library.workDao.findById(id))!;
  }

  StatusTagSaver saverFor(_FakeSource source) => StatusTagSaver(
        source: source,
        workDao: library.workDao,
        store: store,
        activityLog: log,
      );

  test('adds only the status tag and keeps every other bookmark field',
      () async {
    final _FakeSource source = _FakeSource(
      tagsByBookmark: <String, String>{
        '9001': 'comfort read, slow burn',
      },
    );
    final Work work = await insertWork(
      tags: const <String>['comfort read', 'slow burn'],
    );

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.reading);

    expect(result.kind, StatusTagSaveKind.added);
    expect(source.reads, hasLength(1));
    expect(source.reads.single.toString(),
        'https://archiveofourown.org/bookmarks/9001/edit');
    expect(source.posts, hasLength(1));
    final (Uri uri, Map<String, String> fields) = source.posts.single;
    expect(uri.toString(), 'https://archiveofourown.org/bookmarks/9001');
    expect(fields['bookmark[tag_string]'], 'comfort read, slow burn, Reading');
    expect(fields['bookmark[bookmarker_notes]'], 'my note');
    expect(fields['bookmark[collection_names]'], 'Cozy');
    expect(fields['bookmark[private]'], '1');
    expect(fields['_method'], 'put');
    expect(fields['authenticity_token'], 'token-abc');
    expect(fields.containsKey('bookmark[rec]'), isFalse);

    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.readingStatus, ReadingStatus.reading);
    expect(after.bookmarkTags.map((Tag tag) => tag.name),
        <String>['comfort read', 'slow burn', 'Reading']);
    expect(BookmarkMapper.decodeTagNames(after.bookmarkTagsAo3 ?? ''),
        <String>['comfort read', 'slow burn', 'Reading']);
    expect(await store.waiting(), isEmpty);
    final List<TagHistoryEntry> history = await store.history();
    expect(history, hasLength(1));
    expect(
        history.single.after, <String>['comfort read', 'slow burn', 'Reading']);
    final List<ActivityEntry> entries =
        await log.list(kind: ActivityKind.tagEdit);
    expect(entries, hasLength(1));
  });

  test('a bookmark that already has a status tag on AO3 is not changed',
      () async {
    final _FakeSource source = _FakeSource(
      tagsByBookmark: <String, String>{
        '9001': 'comfort read, On Hold',
      },
    );
    final Work work = await insertWork();

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.read);

    expect(result.kind, StatusTagSaveKind.alreadyHasStatus);
    expect(source.reads, hasLength(1));
    expect(source.posts, isEmpty);
    expect(await store.waiting(), isEmpty);
    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.bookmarkTags.map((Tag tag) => tag.name),
        <String>['comfort read']);
  });

  test('a failed read keeps the change waiting and sends nothing', () async {
    final _FakeSource source = _FakeSource()
      ..pageError = const Ao3RateLimited(retryAfter: Duration(minutes: 2));
    final Work work = await insertWork();

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.reading);

    expect(result.kind, StatusTagSaveKind.failed);
    expect(result.message, contains('2 minutes'));
    expect(source.posts, isEmpty);
    final List<PlannedTagEdit> waiting = await store.waiting();
    expect(waiting, hasLength(1));
    expect(waiting.single.state, TagEditState.failed);
    expect(waiting.single.after, <String>['comfort read', 'Reading']);
    expect(waiting.single.error, contains('2 minutes'));
  });

  test('a failed post keeps the change waiting and leaves local tags alone',
      () async {
    final _FakeSource source = _FakeSource(
      tagsByBookmark: <String, String>{'9001': 'comfort read'},
    )..postError = const Ao3NetworkError('The network was offline.');
    final Work work = await insertWork();

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.dropped);

    expect(result.kind, StatusTagSaveKind.failed);
    expect(result.message, contains('offline'));
    expect(source.posts, hasLength(1));
    final List<PlannedTagEdit> waiting = await store.waiting();
    expect(waiting, hasLength(1));
    expect(waiting.single.state, TagEditState.failed);
    expect(waiting.single.after, <String>['comfort read', 'Dropped']);
    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.bookmarkTags.map((Tag tag) => tag.name),
        <String>['comfort read']);
    expect((await store.history()), isEmpty);
  });

  test('a fic with no AO3 bookmark is refused before any request', () async {
    final _FakeSource source = _FakeSource();
    final Work work = await insertWork(bookmarkId: '');

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.reading);

    expect(result.kind, StatusTagSaveKind.noBookmark);
    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
  });

  test('a bookmark of another AO3 user is refused before any request',
      () async {
    final _FakeSource source = _FakeSource();
    final Work work = await insertWork(importSource: WorkSources.ao3Public);

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.reading);

    expect(result.kind, StatusTagSaveKind.notMine);
    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
  });

  test('AO3 tags that differ from my copy are not overwritten', () async {
    final _FakeSource source = _FakeSource(
      tagsByBookmark: <String, String>{
        '9001': 'comfort read, slow burn',
      },
    );
    final Work work = await insertWork();

    final StatusTagSaveResult result =
        await saverFor(source).save(work, ReadingStatus.reading);

    expect(result.kind, StatusTagSaveKind.failed);
    expect(result.message, contains('different bookmark tags'));
    expect(source.posts, isEmpty);
    final Work after = (await library.workDao.findById(work.id!))!;
    expect(after.bookmarkTags.map((Tag tag) => tag.name),
        <String>['comfort read']);
    expect(await store.waiting(), hasLength(1));
  });

  test('every AO3 stop reason has plain words, not a raw error', () {
    const List<Object> errors = <Object>[
      Ao3Blocked(),
      Ao3Challenge(),
      Ao3SessionLimit(200),
      Ao3RequestCancelled(),
    ];
    for (final Object error in errors) {
      final String text = describeStatusTagError(error);
      expect(text, isNot(contains('Ao3')));
      expect(text, isNot(contains('Exception')));
    }
    expect(
        describeStatusTagError(const Ao3RateLimited()), contains('15 minutes'));
  });
}
