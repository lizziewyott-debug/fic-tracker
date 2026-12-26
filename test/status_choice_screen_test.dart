/// Tests for the after-sync reading status chooser.
library;

import 'package:fic_tracker/core/ao3/fetch/ao3_queue_source.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/ao3/write/bookmark_tag_writer.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/status_choice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

/// Waits for a widget after a slow save or dialog, on any machine.
Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  int rounds = 500,
}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder');
}

class _FakeSource implements Ao3PageSource, Ao3FormPoster {
  _FakeSource(this.tagsByBookmark);

  final Map<String, String> tagsByBookmark;
  final List<Uri> reads = <Uri>[];
  final List<(Uri, Map<String, String>)> posts = <(Uri, Map<String, String>)>[];

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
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
    return '<html><body><a href="/users/logout">Log Out</a></body></html>';
  }
}

class _QueueFakeSource extends _FakeSource implements Ao3QueueSource {
  _QueueFakeSource(super.tagsByBookmark, this.gate);

  @override
  final RequestGate gate;

  @override
  void clearCache() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    Ao3WriteSource.shared = null;
    library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    Ao3WriteSource.shared = null;
    revision.dispose();
    await library.dispose();
  });

  Future<void> openChooser(WidgetTester tester, List<int> ids) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey<String>('open-status-choice'),
              onPressed: () => StatusChoiceScreen.open(context, ids),
              child: const Text('Open chooser'),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('open-status-choice')));
    await settleAsync(tester, rounds: 30);
  }

  Future<void> pick(
    WidgetTester tester,
    String dropdownKey,
    String label,
  ) async {
    await tester.tap(find.byKey(ValueKey<String>(dropdownKey)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> toggleAddToAo3(WidgetTester tester) async {
    await tester
        .tap(find.byKey(const ValueKey<String>('status-choice-also-ao3')));
    await tester.pump();
  }

  Future<int> insertBookmarked(
    String title,
    String ao3Id,
    String bookmarkId, {
    List<String> tags = const <String>['comfort read'],
  }) {
    return library.workDao.insert(Work(
      title: title,
      ao3Id: ao3Id,
      bookmarkId: bookmarkId,
      tags: <Tag>[
        for (int i = 0; i < tags.length; i++)
          Tag(name: tags[i], kind: TagKind.bookmark, position: i),
      ],
    ));
  }

  testWidgets('lets me set all statuses at once and change one fic',
      (WidgetTester tester) async {
    final int first = await library.workDao
        .insert(const Work(title: 'First Work', ao3Id: '1'));
    final int second = await library.workDao
        .insert(const Work(title: 'Second Work', ao3Id: '2'));
    final int third = await library.workDao
        .insert(const Work(title: 'Third Work', ao3Id: '3'));

    await openChooser(tester, <int>[first, second, third]);

    expect(find.text('First Work'), findsOneWidget);
    expect(find.text('Second Work'), findsOneWidget);
    expect(find.text('Third Work'), findsOneWidget);

    await pick(tester, 'status-all', 'Read');
    await pick(tester, 'status-choice-$first', 'Reading');
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.reading);
    expect((await library.workDao.findById(second))!.readingStatus,
        ReadingStatus.read);
    expect((await library.workDao.findById(third))!.readingStatus,
        ReadingStatus.read);
    expect(find.byKey(const ValueKey<String>('open-status-choice')),
        findsOneWidget);
  });

  testWidgets('the chooser cannot close without saving and can keep Pending',
      (WidgetTester tester) async {
    final int first = await library.workDao.insert(const Work(
      title: 'First Work',
      ao3Id: '1',
      bookmarkId: '9601',
      readingStatus: ReadingStatus.pending,
    ));

    await openChooser(tester, <int>[first]);
    expect(find.byKey(const ValueKey<String>('status-choice-not-now')),
        findsNothing);

    // System back does not close the chooser.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(StatusChoiceScreen), findsOneWidget);

    // Keep the Pending status and press Save to answer the choice.
    expect(find.text('Pending'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    final Work after = (await library.workDao.findById(first))!;
    expect(after.readingStatus, ReadingStatus.pending);
    expect(
        await StatusChoiceStore(library.settings).answered(), contains(first));
    expect(find.byKey(const ValueKey<String>('open-status-choice')),
        findsOneWidget);
  });

  testWidgets('the AO3 tag option is off by default and sends nothing',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9101': 'comfort read',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked('First Work', '1', '9101');

    await openChooser(tester, <int>[first]);
    await pick(tester, 'status-choice-$first', 'Reading');
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.reading);
    expect(find.byKey(const ValueKey<String>('open-status-choice')),
        findsOneWidget);
  });

  testWidgets('adds the chosen status tag after the preview is confirmed',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9101': 'comfort read, slow burn',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked(
      'First Work',
      '1',
      '9101',
      tags: const <String>['comfort read', 'slow burn'],
    );

    await openChooser(tester, <int>[first]);
    await pick(tester, 'status-choice-$first', 'Reading');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    expect(find.text('Add status tags on AO3?'), findsOneWidget);
    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.reading,
        reason: 'the app status is saved before the AO3 preview');

    await tester
        .tap(find.byKey(const ValueKey<String>('status-ao3-preview-save')));
    await waitFor(tester, find.text('Statuses saved'));

    expect(source.reads, hasLength(1));
    expect(source.posts, hasLength(1));
    final (Uri uri, Map<String, String> fields) = source.posts.single;
    expect(uri.toString(), 'https://archiveofourown.org/bookmarks/9101');
    expect(fields['bookmark[tag_string]'], 'comfort read, slow burn, Reading');
    expect(fields['bookmark[bookmarker_notes]'], 'my note');
    expect(fields['bookmark[collection_names]'], 'Cozy');
    expect(fields['bookmark[private]'], '1');
    expect(find.text('Statuses saved'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);

    final Work after = (await library.workDao.findById(first))!;
    expect(after.readingStatus, ReadingStatus.reading);
    expect(after.bookmarkTags.map((Tag tag) => tag.name),
        <String>['comfort read', 'slow burn', 'Reading']);
    expect(find.byKey(const ValueKey<String>('open-status-choice')),
        findsOneWidget);
  });

  testWidgets('a bookmark that already has a status tag on AO3 is skipped',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9101': 'comfort read, On Hold',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked('First Work', '1', '9101');

    await openChooser(tester, <int>[first]);
    await pick(tester, 'status-choice-$first', 'Reading');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('status-ao3-preview-save')));
    await settleAsync(tester, rounds: 40);

    expect(source.posts, isEmpty);
    expect(
        find.textContaining('already had a status tag on AO3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);
  });

  testWidgets('more than one bookmark is tested first, then the rest are saved',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9101': 'tag one',
      '9102': 'tag two',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked(
      'First Work',
      '1',
      '9101',
      tags: const <String>['tag one'],
    );
    final int second = await insertBookmarked(
      'Second Work',
      '2',
      '9102',
      tags: const <String>['tag two'],
    );

    await openChooser(tester, <int>[first, second]);
    await pick(tester, 'status-all', 'Read');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('status-ao3-preview-save')));
    await settleAsync(tester, rounds: 30);

    expect(find.text('Pick one bookmark for a live test'), findsOneWidget);
    expect(source.posts, isEmpty);

    await tester.tap(find.byKey(ValueKey<String>('status-test-$first')));
    await waitFor(tester, find.text('The test worked'));

    expect(find.text('The test worked'), findsOneWidget);
    expect(source.posts, hasLength(1));
    expect(source.posts.single.$2['bookmark[tag_string]'], 'tag one, Read');

    await tester
        .tap(find.byKey(const ValueKey<String>('status-test-continue')));
    await waitFor(tester, find.text('Statuses saved'));

    expect(source.posts, hasLength(2));
    expect(source.posts.last.$2['bookmark[tag_string]'], 'tag two, Read');
    expect(find.text('Statuses saved'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);

    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.read);
    expect((await library.workDao.findById(second))!.readingStatus,
        ReadingStatus.read);
    final Work secondAfter = (await library.workDao.findById(second))!;
    expect(secondAfter.bookmarkTags.map((Tag tag) => tag.name),
        <String>['tag two', 'Read']);
  });

  testWidgets('cancelling the AO3 preview still keeps the saved status',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9101': 'comfort read',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked('First Work', '1', '9101');

    await openChooser(tester, <int>[first]);
    await pick(tester, 'status-choice-$first', 'Reading');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.reading);
    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-cancel')));
    await settleAsync(tester, rounds: 30);

    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
    expect((await library.workDao.findById(first))!.readingStatus,
        ReadingStatus.reading);
    expect(find.byKey(const ValueKey<String>('open-status-choice')),
        findsOneWidget);
  });

  testWidgets('a bulk test moves on when the test bookmark has a status tag',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9201': 'comfort read, On Hold',
      '9202': 'tag two',
    });
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked('First Work', '1', '9201');
    final int second = await insertBookmarked(
      'Second Work',
      '2',
      '9202',
      tags: const <String>['tag two'],
    );

    await openChooser(tester, <int>[first, second]);
    await pick(tester, 'status-all', 'Read');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('status-ao3-preview-save')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(ValueKey<String>('status-test-$first')));
    await waitFor(tester, find.text('Statuses saved'));

    expect(source.posts, hasLength(1));
    expect(source.posts.single.$2['bookmark[tag_string]'], 'tag two, Read');
    expect(find.text('Statuses saved'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);
    expect((await library.workDao.findById(second))!.readingStatus,
        ReadingStatus.read);
  });

  testWidgets('a bookmark from someone else is never sent to AO3',
      (WidgetTester tester) async {
    final _FakeSource source = _FakeSource(<String, String>{
      '9301': 'comfort read',
    });
    Ao3WriteSource.shared = source;
    final int id = await library.workDao.insert(const Work(
      title: 'Their Work',
      ao3Id: '3',
      bookmarkId: '9301',
      importSource: WorkSources.ao3Public,
      tags: <Tag>[
        Tag(name: 'comfort read', kind: TagKind.bookmark, position: 0),
      ],
    ));

    await openChooser(tester, <int>[id]);
    await pick(tester, 'status-choice-$id', 'Reading');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);

    expect(source.reads, isEmpty);
    expect(source.posts, isEmpty);
    expect(find.textContaining('bookmark that is yours'), findsOneWidget);
    expect((await library.workDao.findById(id))!.readingStatus,
        ReadingStatus.reading);
    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);
  });

  testWidgets('a bulk save stops before the app session request limit',
      (WidgetTester tester) async {
    final RequestGate gate =
        RequestGate(minimumGap: Duration.zero, maxRequests: 3);
    await gate.run<int>(() async => 1);
    final _QueueFakeSource source = _QueueFakeSource(
      <String, String>{
        '9401': 'tag one',
        '9402': 'tag two',
      },
      gate,
    );
    Ao3WriteSource.shared = source;
    final int first = await insertBookmarked(
      'First Work',
      '1',
      '9401',
      tags: const <String>['tag one'],
    );
    final int second = await insertBookmarked(
      'Second Work',
      '2',
      '9402',
      tags: const <String>['tag two'],
    );

    await openChooser(tester, <int>[first, second]);
    await pick(tester, 'status-all', 'Read');
    await toggleAddToAo3(tester);
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('status-ao3-preview-save')));
    await settleAsync(tester, rounds: 40);

    expect(source.posts, hasLength(1));
    expect(source.posts.single.$2['bookmark[tag_string]'], 'tag one, Read');
    expect(
        find.textContaining('limited number of AO3 requests'), findsOneWidget);
    expect(find.text('1 bookmark was not sent to AO3.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('status-ao3-done')));
    await settleAsync(tester, rounds: 30);
  });

  test('answered status choices are kept in settings', () async {
    final StatusChoiceStore store = StatusChoiceStore(library.settings);
    expect(await store.answered(), isEmpty);
    await store.remember(<int>[3, 1, 2]);
    expect(await store.answered(), <int>{1, 2, 3});
    await store.forget(<int>[2]);
    expect(await store.answered(), <int>{1, 3});
  });
}
