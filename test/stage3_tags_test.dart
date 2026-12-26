/// Stage 3 tag tools: rename and merge plans, cleanup suggestions, tag usage,
/// presets, local apply with Undo, and the slow AO3 batch runner.
///
/// No network: made-up AO3 pages and a fake page source. The database is a
/// real SQLite file in a temp folder.
library;

import 'dart:async';
import 'dart:io';

import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/write/bookmark_tag_writer.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/tags/tag_batch_service.dart';
import 'package:fic_tracker/core/tags/tag_batch_store.dart';
import 'package:fic_tracker/core/tags/tag_edit_store.dart';
import 'package:fic_tracker/core/tags/tag_workshop.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

String sample(String name) =>
    File('test/fixtures/ao3/$name').readAsStringSync();

/// An AO3 reader that answers made-up pages and records every request.
class _FakeSource implements Ao3PageSource, Ao3FormPoster {
  _FakeSource({String? html, this.pageError})
      : html = html ?? sample('bookmark_edit.html');

  String html;
  Object? pageError;
  Completer<void>? readGate;
  final List<Uri> reads = <Uri>[];
  final List<(Uri, Map<String, String>)> posts = <(Uri, Map<String, String>)>[];

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
    final Completer<void>? gate = readGate;
    if (gate != null) {
      await gate.future;
    }
    final Object? error = pageError;
    if (error != null) {
      throw error;
    }
    return html;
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
    return '<html><body><a href="/users/logout">Log Out</a></body></html>';
  }
}

Work _work({
  String title = 'The Lantern Keeper',
  String? bookmarkId = '9001',
  List<String> bookmarkTags = const <String>['comfort read'],
  String? importSource = WorkSources.ao3Import,
}) {
  return Work(
    title: title,
    bookmarkId: bookmarkId,
    importSource: importSource,
    ao3Id: '1234567',
    bookmarkTagsAo3: bookmarkTags.join(', '),
    tags: <Tag>[
      const Tag(name: 'Made Up Fandom', kind: TagKind.fandom, position: 0),
      for (int i = 0; i < bookmarkTags.length; i++)
        Tag(name: bookmarkTags[i], kind: TagKind.bookmark, position: 1 + i),
    ],
  );
}

int _nextAo3 = 1000000;

Future<Work> _insert(TestLibrary library, Work work) async {
  final int id = await library.workDao.insert(
    work.copyWith(ao3Id: '${_nextAo3++}'),
  );
  return (await library.workDao.findById(id))!;
}

Future<void> _until(bool Function() check) async {
  for (int i = 0; i < 200; i++) {
    if (check()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('The expected state did not arrive.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tag plans', () {
    test('rename matches capital letters and extra spaces, and removes doubles',
        () async {
      final List<Work> works = <Work>[
        _work(title: 'A', bookmarkTags: <String>['Comfort  Read', 'favorite']),
        _work(title: 'B', bookmarkTags: <String>['favorite', 'comfort read']),
        _work(title: 'C', bookmarkTags: <String>['slow burn']),
      ];
      final List<TagChangeRow> rows =
          buildTagReplacePlan(works, <String>{'comfort read'}, 'Cozy Read');
      expect(rows, hasLength(2));
      expect(rows.first.title, 'A');
      expect(rows.first.after, <String>['Cozy Read', 'favorite']);
      expect(rows.last.title, 'B');
      expect(rows.last.after, <String>['favorite', 'Cozy Read']);

      // Merging into a tag that a fic already has drops the duplicate.
      final List<TagChangeRow> merged =
          buildTagReplacePlan(works, <String>{'comfort read'}, 'favorite');
      expect(merged.first.after, <String>['favorite']);
      expect(merged.last.after, <String>['favorite']);
    });

    test('a preset adds only missing tags and never removes one', () {
      final List<Work> works = <Work>[
        _work(title: 'A', bookmarkTags: <String>['Read']),
        _work(title: 'B', bookmarkTags: <String>['favorite', 'Read']),
      ];
      final List<TagChangeRow> rows =
          buildTagAddPlan(works, <String>['read', 'Favorite', 'Reread']);
      expect(rows, hasLength(2));
      expect(rows.first.after, <String>['Read', 'Favorite', 'Reread']);
      expect(rows.last.after, <String>['favorite', 'Read', 'Reread']);
      expect(rows.last.before, <String>['favorite', 'Read']);
    });
  });

  group('cleanup suggestions', () {
    test('groups different capitals, spacing, punctuation and small typos', () {
      final List<TagUsage> usage = collectTagUsageSpellings(<Work>[
        _work(title: 'A', bookmarkTags: <String>[
          'Comfort Read',
          'comfort-read',
          'comfort read',
          'Comfort Raed',
          'slow burn',
        ]),
        _work(title: 'B', bookmarkTags: <String>['comfort read']),
      ]);
      final List<TagCleanupSuggestion> suggestions =
          findTagCleanupSuggestions(usage);
      expect(suggestions, hasLength(1));
      final TagCleanupSuggestion group = suggestions.single;
      expect(
          group.names,
          containsAll(<String>[
            'Comfort Read',
            'comfort-read',
            'comfort read',
            'Comfort Raed',
          ]));
      expect(group.names, isNot(contains('slow burn')));
      expect(group.isTypo, isTrue);
      expect(group.suggestedTarget, 'comfort read');
      expect(group.counts['comfort read'], 2);

      // Nothing in the tag list changed just by asking.
      expect(usage.length, 5);
    });

    test('tags that already match exactly are not suggested', () {
      final List<TagUsage> usage = collectTagUsageSpellings(<Work>[
        _work(title: 'A', bookmarkTags: <String>['slow burn', 'favorite']),
      ]);
      expect(findTagCleanupSuggestions(usage), isEmpty);
    });
  });

  group('tag usage', () {
    test('counts once per fic, keeps never-used names, and sorts both ways',
        () {
      final List<TagUsage> usage = collectTagUsage(
        <Work>[
          _work(title: 'A', bookmarkTags: <String>['Comfort Read', 'once']),
          _work(title: 'B', bookmarkTags: <String>['comfort read', 'favorite']),
          _work(title: 'C', bookmarkTags: <String>['favorite']),
        ],
        extraNames: <String>['Read', 'Favorite'],
      );
      final Map<String, int> byName = <String, int>{
        for (final TagUsage tag in usage) tag.name.toLowerCase(): tag.count,
      };
      expect(byName['comfort read'], 2);
      expect(byName['favorite'], 2);
      expect(byName['once'], 1);
      expect(byName['read'], 0);

      final List<TagUsage> high = sortTagUsage(usage, TagUsageSort.countHigh);
      expect(high.first.count, 2);
      expect(high.last.count, 0);
      final List<TagUsage> low = sortTagUsage(usage, TagUsageSort.countLow);
      expect(low.first.count, 0);
      final List<TagUsage> az = sortTagUsage(usage, TagUsageSort.nameAZ);
      expect(az.first.name.toLowerCase(), 'comfort read');
      final List<TagUsage> za = sortTagUsage(usage, TagUsageSort.nameZA);
      expect(za.first.name.toLowerCase(), 'read');
    });
  });

  group('presets and local history', () {
    late TestLibrary library;
    setUp(() async => library = await TestLibrary.open());
    tearDown(() async => library.dispose());

    test('presets save, edit, delete and survive a bad stored value', () async {
      final TagPresetStore store = TagPresetStore(library.settings);
      expect(await store.list(), isEmpty);
      final TagPreset saved = await store.save(
        name: 'Cozy night',
        tags: <String>['Read', 'Favorite', 'read', ' Reread '],
      );
      expect(saved.tags, <String>['Read', 'Favorite', 'Reread']);
      expect((await store.list()).single.name, 'Cozy night');

      await store
          .save(id: saved.id, name: 'Cozy night', tags: <String>['Read']);
      expect((await store.list()).single.tags, <String>['Read']);
      await store.delete(saved.id);
      expect(await store.list(), isEmpty);

      await library.settings.write(TagPresetStore.settingsKey, '{not json');
      expect(await store.list(), isEmpty);
      expect(SyncFile.isSharedSetting(TagPresetStore.settingsKey), isTrue);
    });

    test('local apply changes the app only, logs it, and Undo puts it back',
        () async {
      final Work one = await _insert(
          library,
          _work(
              title: 'One',
              bookmarkTags: <String>['comfort read', 'favorite']));
      final Work two = await _insert(
          library,
          _work(
              title: 'Two',
              bookmarkId: '9002',
              bookmarkTags: <String>['comfort read']));
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[one, two],
        <String>{'comfort read'},
        'cozy',
      );
      expect(rows, hasLength(2));

      final TagLocalTagService service = TagLocalTagService(
        workDao: library.workDao,
        history: TagLocalHistoryStore.fromAppDatabase(library.database),
        activityLog: ActivityLog(rootFolder: library.directory.path),
      );
      final TagLocalApplyResult result = await service.apply(
        rows: rows,
        description: 'Renamed tag comfort read to cozy',
      );
      expect(result.count, 2);

      final Work afterOne = (await library.workDao.findById(one.id!))!;
      expect(bookmarkTagNames(afterOne), <String>['cozy', 'favorite']);
      expect(afterOne.bookmarkTagsAo3, 'comfort read, favorite',
          reason: 'AO3 was not touched');
      expect(bookmarkTagNames((await library.workDao.findById(two.id!))!),
          <String>['cozy']);
      expect((await library.workDao.all()), hasLength(2),
          reason: 'no fic or bookmark is deleted');

      final List<TagLocalHistoryEntry> history =
          await TagLocalHistoryStore.fromAppDatabase(library.database)
              .history();
      expect(history, hasLength(2));
      final List<ActivityEntry> log =
          await ActivityLog(rootFolder: library.directory.path)
              .list(kind: ActivityKind.tagEdit);
      expect(log, hasLength(1));
      expect(log.single.action, contains('comfort read'));

      final int undone = await service.undoBatch(result.batchId);
      expect(undone, 2);
      expect(bookmarkTagNames((await library.workDao.findById(one.id!))!),
          <String>['comfort read', 'favorite']);
      expect(bookmarkTagNames((await library.workDao.findById(two.id!))!),
          <String>['comfort read']);
      expect(
        (await TagLocalHistoryStore.fromAppDatabase(library.database).history())
            .every((TagLocalHistoryEntry entry) => entry.undone),
        isTrue,
      );
      expect(
        await ActivityLog(rootFolder: library.directory.path)
            .list(kind: ActivityKind.tagEdit),
        hasLength(2),
      );
    });
  });

  group('AO3 batch runner', () {
    late TestLibrary library;
    late TagEditStore edits;
    late ActivityLog log;

    setUp(() async {
      library = await TestLibrary.open();
      edits = TagEditStore.fromAppDatabase(library.database);
      log = ActivityLog(rootFolder: library.directory.path);
    });
    tearDown(() async => library.dispose());

    BookmarkTagBatchRunner runnerFor(
      _FakeSource source, {
      Duration minGap = Duration.zero,
      TagBatchWait? wait,
      void Function(TagBatchProgress)? onProgress,
      Future<TagConflictChoice?> Function(BookmarkEditPreview)? onConflict,
    }) {
      return BookmarkTagBatchRunner(
        source: source,
        workDao: library.workDao,
        store: edits,
        activityLog: log,
        minGap: minGap,
        wait: wait,
        onProgress: onProgress,
        onConflict: onConflict,
      );
    }

    test('only the tag line is sent, with a gap between requests, and history',
        () async {
      final Work one = await _insert(
        library,
        _work(
          title: 'The Lantern Keeper',
          bookmarkId: '9001',
          bookmarkTags: <String>['comfort read', 'slow burn'],
        ),
      );
      final Work two = await _insert(
        library,
        _work(
          title: 'Second Story',
          bookmarkId: '9002',
          bookmarkTags: <String>['comfort read', 'slow burn'],
        ),
      );
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[one, two],
        <String>{'comfort read'},
        'cozy read',
      );
      final _FakeSource source = _FakeSource();
      final List<Duration> waits = <Duration>[];
      final List<TagBatchProgress> progress = <TagBatchProgress>[];
      final TagBatchResult result = await runnerFor(
        source,
        minGap: const Duration(seconds: 10),
        wait: (Duration duration) async => waits.add(duration),
        onProgress: progress.add,
      ).run(rows);

      expect(result.saved, 2);
      expect(result.failed, 0);
      expect(source.reads, hasLength(2));
      expect(source.posts, hasLength(2));
      expect(waits, hasLength(3),
          reason: 'four requests need three gaps between them');
      expect(
          waits.every((Duration d) => d >= const Duration(seconds: 5)), isTrue);
      for (final (Uri uri, Map<String, String> fields) in source.posts) {
        expect(uri.toString(), 'https://archiveofourown.org/bookmarks/9001');
        expect(fields['bookmark[tag_string]'], 'cozy read, slow burn');
        expect(fields['bookmark[bookmarker_notes]'], 'Read this on the train.');
        expect(fields['bookmark[collection_names]'], 'Cozy Reads');
        expect(fields['bookmark[private]'], '1');
        expect(fields.containsKey('bookmark[rec]'), isFalse);
        expect(
          fields.keys.where((String key) =>
              !key.startsWith('bookmark[') &&
              key != '_method' &&
              key != 'authenticity_token'),
          isEmpty,
        );
      }
      expect(progress.last.saved, 2);
      expect(progress.last.done, 2);
      expect(progress.last.total, 2);
      expect(await edits.waiting(), isEmpty);
      expect(await edits.history(), hasLength(2));
      final Work after = (await library.workDao.findById(one.id!))!;
      expect(bookmarkTagNames(after), <String>['cozy read', 'slow burn']);
      expect(await library.workDao.all(), hasLength(2));
      expect((await log.list(kind: ActivityKind.tagEdit)), hasLength(2));
    });

    test('a difference on AO3 is shown, and keeping AO3 sends nothing',
        () async {
      // The made-up page has "comfort read, slow burn"; the app has "favorite".
      final Work work = await _insert(
        library,
        _work(bookmarkTags: <String>['favorite']),
      );
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[work],
        <String>{'favorite'},
        'favorite read',
      );
      final _FakeSource source = _FakeSource();
      final List<BookmarkEditPreview> seen = <BookmarkEditPreview>[];
      final TagBatchResult result = await runnerFor(
        source,
        onConflict: (BookmarkEditPreview preview) async {
          seen.add(preview);
          return TagConflictChoice.keepAo3;
        },
      ).run(rows);

      expect(seen, hasLength(1));
      expect(seen.single.hasConflict, isTrue);
      expect(source.posts, isEmpty);
      expect(result.saved, 0);
      expect(result.unchanged, 1);
      expect(await edits.waiting(), isEmpty);
      expect(await edits.history(), isEmpty);
      expect(bookmarkTagNames((await library.workDao.findById(work.id!))!),
          <String>['comfort read', 'slow burn']);
    });

    test('pause holds the next request and resume finishes it', () async {
      final Work work = await _insert(
        library,
        _work(bookmarkTags: <String>['comfort read', 'slow burn']),
      );
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[work],
        <String>{'comfort read'},
        'cozy',
      );
      final _FakeSource source = _FakeSource();
      final Completer<void> gate = Completer<void>();
      source.readGate = gate;
      final List<TagBatchProgress> progress = <TagBatchProgress>[];
      final BookmarkTagBatchRunner runner =
          runnerFor(source, onProgress: progress.add);
      final Future<TagBatchResult> future = runner.run(rows);

      await _until(() => source.reads.isNotEmpty);
      runner.pause();
      gate.complete();
      await _until(() =>
          runner.isPaused && progress.any((TagBatchProgress p) => p.paused));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(source.posts, isEmpty, reason: 'paused before the save');

      runner.resume();
      final TagBatchResult result = await future;
      expect(result.saved, 1);
      expect(source.posts, hasLength(1));
    });

    test('cancel stops before the save and leaves nothing waiting', () async {
      final Work work = await _insert(
        library,
        _work(bookmarkTags: <String>['comfort read', 'slow burn']),
      );
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[work],
        <String>{'comfort read'},
        'cozy',
      );
      final _FakeSource source = _FakeSource();
      final Completer<void> gate = Completer<void>();
      source.readGate = gate;
      final BookmarkTagBatchRunner runner = runnerFor(source);
      final Future<TagBatchResult> future = runner.run(rows);

      await _until(() => source.reads.isNotEmpty);
      runner.cancel();
      gate.complete();
      final TagBatchResult result = await future;
      expect(result.cancelled, isTrue);
      expect(result.saved, 0);
      expect(source.reads, hasLength(1));
      expect(source.posts, isEmpty);
      expect(await edits.waiting(), isEmpty);
      expect(await edits.history(), isEmpty);
    });

    test('AO3 saying retry later stops the batch and keeps the reason',
        () async {
      final Work work = await _insert(
        library,
        _work(bookmarkTags: <String>['comfort read', 'slow burn']),
      );
      final List<TagChangeRow> rows = buildTagReplacePlan(
        <Work>[work],
        <String>{'comfort read'},
        'cozy',
      );
      final _FakeSource source = _FakeSource(
        pageError: const Ao3RateLimited(
          retryAfter: Duration(minutes: 2),
          message: 'Try later.',
        ),
      );
      final TagBatchResult result = await runnerFor(source).run(rows);
      expect(result.failed, 1);
      expect(result.stoppedMessage, contains('2'));
      expect(source.posts, isEmpty);
      final List<PlannedTagEdit> waiting = await edits.waiting();
      expect(waiting, hasLength(1));
      expect(waiting.single.state, TagEditState.failed);
      expect(waiting.single.error, contains('2'));
    });
  });
}
