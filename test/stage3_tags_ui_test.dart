/// Stage 3 screens: rename with preview and every affected fic, apply in the
/// app only with Undo, Save to AO3 with a live test, cleanup preview, tag
/// usage filters, presets, and tag history.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/write/bookmark_tag_writer.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/tags/tag_batch_store.dart';
import 'package:fic_tracker/core/tags/tag_edit_store.dart';
import 'package:fic_tracker/core/tags/tag_workshop.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/tags/bookmark_tag_tools_screen.dart';
import 'package:fic_tracker/ui/tags/tag_cleanup_screen.dart';
import 'package:fic_tracker/ui/tags/tag_presets_screen.dart';
import 'package:fic_tracker/ui/tags/tag_rename_screen.dart';
import 'package:fic_tracker/ui/tags/tag_usage_screen.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

String _fixture() =>
    File('test/fixtures/ao3/bookmark_edit.html').readAsStringSync();

class _FakeSource implements Ao3PageSource, Ao3FormPoster {
  String html = _fixture();
  final List<Uri> reads = <Uri>[];
  final List<(Uri, Map<String, String>)> posts = <(Uri, Map<String, String>)>[];

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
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

int _ao3 = 2000000;

Work _work({
  required String title,
  required List<String> tags,
  String? bookmarkId = '9001',
}) {
  return Work(
    title: title,
    ao3Id: '${_ao3++}',
    bookmarkId: bookmarkId,
    importSource: WorkSources.ao3Import,
    bookmarkTagsAo3: tags.join(', '),
    tags: <Tag>[
      const Tag(name: 'Made Up Fandom', kind: TagKind.fandom, position: 0),
      for (int i = 0; i < tags.length; i++)
        Tag(name: tags[i], kind: TagKind.bookmark, position: 1 + i),
    ],
  );
}

Future<Work> _insert(TestLibrary library, Work work) async {
  final int id = await library.workDao.insert(work);
  return (await library.workDao.findById(id))!;
}

Future<List<String>> _tagsOf(TestLibrary library, int id) async {
  final Work? work = await library.workDao.findById(id);
  return work == null ? <String>[] : bookmarkTagNames(work);
}

/// Waits for real database and dialog work under a busy full test run.
Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 500}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late TestDownloads parts;
  late ThemeController themes;
  late BackupService backups;
  late ValueNotifier<int> revision;

  Future<void> openLibrary() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );
    revision = ValueNotifier<int>(0);
  }

  tearDown(() async {
    Ao3WriteSource.shared = null;
    debugDefaultTargetPlatformOverride = null;
    revision.dispose();
    await library.dispose();
  });

  Widget harness(Widget home) {
    return AppScope(
      database: library.database,
      workDao: library.workDao,
      settingsDao: library.settings,
      backupService: backups,
      themes: themes,
      rootFolder: library.directory.path,
      appVersion: '1.5.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(themes.lightPalette),
        home: home,
      ),
    );
  }

  testWidgets(
      'rename shows count and every affected fic, applies locally, undoes',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late Work one;
    late Work two;
    await tester.runAsync(() async {
      await openLibrary();
      one = await _insert(
          library,
          _work(
              title: 'The Lantern Keeper',
              tags: <String>['Comfort Read', 'favorite']));
      two = await _insert(
          library,
          _work(
              title: 'Second Story',
              bookmarkId: '9002',
              tags: <String>['comfort read']));
      await _insert(
          library,
          _work(
              title: 'Other Fic',
              bookmarkId: '9003',
              tags: <String>['slow burn']));
    });

    await tester.pumpWidget(harness(const TagRenameScreen(
      initialFrom: 'Comfort Read',
      minGap: Duration.zero,
    )));
    await settleAsync(tester, rounds: 50);

    await tester.enterText(
        find.byKey(const ValueKey<String>('tag-rename-to')), 'cozy');
    await tester.pump();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('tag-rename-count')))
          .data,
      contains('2'),
    );
    expect(find.byKey(ValueKey<String>('tag-rename-row-${one.id}')),
        findsOneWidget);
    expect(find.byKey(ValueKey<String>('tag-rename-row-${two.id}')),
        findsOneWidget);
    expect(find.text('Other Fic'), findsNothing);

    // Apply in the app only: confirm preview, then check the library.
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-rename-apply-local')));
    await settleAsync(tester, rounds: 30);
    expect(find.byKey(const ValueKey<String>('tag-rename-local-save')),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-rename-local-save')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('tag-rename-undo-local')));
    await settleAsync(tester, rounds: 20);

    final List<String> oneTags =
        await tester.runAsync(() => _tagsOf(library, one.id!)) ?? <String>[];
    expect(oneTags, <String>['cozy', 'favorite']);
    expect(
      await tester.runAsync(() => _tagsOf(library, two.id!)),
      <String>['cozy'],
    );
    final int count = await tester
            .runAsync(() async => (await library.workDao.all()).length) ??
        0;
    expect(count, 3, reason: 'no bookmark or fic is deleted');

    // Undo puts the old tags back.
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('tag-rename-undo-local')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-rename-undo-local')));
    await settleAsync(tester, rounds: 50);
    expect(await tester.runAsync(() => _tagsOf(library, one.id!)),
        <String>['Comfort Read', 'favorite']);
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['comfort read']);
    expect(
        await tester.runAsync(() async =>
            (await ActivityLog(rootFolder: library.directory.path)
                    .list(kind: ActivityKind.tagEdit))
                .length),
        greaterThanOrEqualTo(2));
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Save to AO3 tests one bookmark first, then saves the rest',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late Work one;
    late Work two;
    await tester.runAsync(() async {
      await openLibrary();
      one = await _insert(
          library,
          _work(
              title: 'The Lantern Keeper',
              bookmarkId: '9001',
              tags: <String>['comfort read', 'slow burn']));
      two = await _insert(
          library,
          _work(
              title: 'Second Story',
              bookmarkId: '9002',
              tags: <String>['comfort read', 'slow burn']));
    });
    final _FakeSource source = _FakeSource();
    Ao3WriteSource.shared = source;

    await tester.pumpWidget(harness(const TagRenameScreen(
      initialFrom: 'comfort read',
      minGap: Duration.zero,
      wait: _noWait,
    )));
    await _waitFor(tester, find.byKey(const ValueKey<String>('tag-rename-to')));
    await settleAsync(tester, rounds: 10);
    await tester.enterText(
        find.byKey(const ValueKey<String>('tag-rename-to')), 'cozy read');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('tag-rename-save-ao3')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('tag-rename-preview-save')));
    await settleAsync(tester, rounds: 10);
    // The preview shows the count and the estimated time.
    expect(find.textContaining('This will change 2 fics.'), findsOneWidget);
    expect(find.textContaining('Estimated time'), findsWidgets);
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-rename-preview-save')));
    await _waitFor(
        tester, find.byKey(ValueKey<String>('tag-rename-test-${one.id}')));
    await settleAsync(tester, rounds: 10);

    // One live test bookmark is picked first; nothing else is sent yet.
    expect(find.byKey(ValueKey<String>('tag-rename-test-${one.id}')),
        findsOneWidget);
    expect(source.posts, isEmpty);
    await tester.tap(find.byKey(ValueKey<String>('tag-rename-test-${one.id}')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('tag-rename-test-continue')));
    await settleAsync(tester, rounds: 10);
    expect(find.byKey(const ValueKey<String>('tag-rename-test-continue')),
        findsOneWidget);
    expect(source.posts, hasLength(1));
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-rename-test-continue')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('tag-rename-result')));
    await settleAsync(tester, rounds: 20);

    expect(source.posts, hasLength(2));
    for (final (Uri _, Map<String, String> fields) in source.posts) {
      expect(fields['bookmark[tag_string]'], 'cozy read, slow burn');
      expect(fields['bookmark[bookmarker_notes]'], 'Read this on the train.');
    }
    expect(await tester.runAsync(() => _tagsOf(library, one.id!)),
        <String>['cozy read', 'slow burn']);
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['cozy read', 'slow burn']);
    expect(
      await tester.runAsync(
          () => TagEditStore.fromAppDatabase(library.database).history()),
      hasLength(2),
    );
    expect(
      await tester.runAsync(
          () => TagEditStore.fromAppDatabase(library.database).waiting()),
      isEmpty,
    );
    expect(find.byKey(const ValueKey<String>('tag-rename-result')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('cleanup shows suggestions and only previews after I press',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late Work one;
    late Work two;
    await tester.runAsync(() async {
      await openLibrary();
      one = await _insert(library,
          _work(title: 'A Fic', tags: <String>['Comfort Read', 'slow burn']));
      two = await _insert(
          library,
          _work(
              title: 'B Fic',
              bookmarkId: '9002',
              tags: <String>['comfort read']));
    });

    await tester
        .pumpWidget(harness(const TagCleanupScreen(minGap: Duration.zero)));
    await settleAsync(tester, rounds: 50);

    expect(find.byKey(const ValueKey<String>('tag-cleanup-suggestion-0')),
        findsOneWidget);
    expect(find.textContaining('Comfort Read'), findsWidgets);
    // Nothing changed before I picked anything.
    expect(await tester.runAsync(() => _tagsOf(library, one.id!)),
        <String>['Comfort Read', 'slow burn']);
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['comfort read']);

    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('tag-cleanup-preview-0')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-cleanup-preview-0')));
    await settleAsync(tester, rounds: 50);
    expect(find.byKey(const ValueKey<String>('tag-merge-sources')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('tag-rename-count')), findsOneWidget);
    // Still nothing changed just by opening the preview.
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['comfort read']);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('usage lists counts, once, never used, and sorts',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.runAsync(() async {
      await openLibrary();
      await _insert(
          library, _work(title: 'A', tags: <String>['favorite', 'once']));
      await _insert(
          library,
          _work(
              title: 'B',
              bookmarkId: '9002',
              tags: <String>['favorite', 'comfort read']));
      await TagPresetStore.fromAppDatabase(library.database)
          .save(name: 'Night', tags: <String>['Read']);
    });

    await tester.pumpWidget(harness(const TagUsageScreen()));
    await settleAsync(tester, rounds: 50);

    expect(find.byKey(const ValueKey<String>('tag-usage-row-favorite')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-once')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-Read')),
        findsOneWidget);
    expect(find.textContaining('Used on 2 fics'), findsOneWidget);
    expect(find.text('Never used'), findsWidgets);

    await tester
        .tap(find.byKey(const ValueKey<String>('tag-usage-filter-never-used')));
    await settleAsync(tester, rounds: 20);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-Read')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-favorite')),
        findsNothing);

    await tester
        .tap(find.byKey(const ValueKey<String>('tag-usage-filter-used-once')));
    await settleAsync(tester, rounds: 20);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-once')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tag-usage-row-comfort read')),
        findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('tag-usage-filter-all')));
    await settleAsync(tester, rounds: 20);
    expect(
      find.byKey(const ValueKey<String>('tag-usage-open-favorite')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('presets save, apply to many, and history undoes locally',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late Work one;
    late Work two;
    await tester.runAsync(() async {
      await openLibrary();
      one = await _insert(
          library, _work(title: 'A Fic', tags: <String>['comfort read']));
      two = await _insert(
          library,
          _work(
              title: 'B Fic', bookmarkId: '9002', tags: <String>['slow burn']));
    });

    await tester
        .pumpWidget(harness(const TagPresetsScreen(minGap: Duration.zero)));
    await settleAsync(tester, rounds: 50);
    expect(
        find.byKey(const ValueKey<String>('tag-preset-none')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('tag-preset-new')));
    await settleAsync(tester, rounds: 20);
    await tester.enterText(
        find.byKey(const ValueKey<String>('tag-preset-name')), 'Cozy');
    await tester.enterText(
        find.byKey(const ValueKey<String>('tag-preset-tags')),
        'Read, Favorite, Reread');
    await tester.tap(find.byKey(const ValueKey<String>('tag-preset-save')));
    await settleAsync(tester, rounds: 40);

    final TagPreset preset = (await tester.runAsync(
            () => TagPresetStore.fromAppDatabase(library.database).list()))!
        .single;
    expect(preset.tags, <String>['Read', 'Favorite', 'Reread']);
    expect(find.byKey(ValueKey<String>('tag-preset-${preset.id}')),
        findsOneWidget);

    await tester
        .tap(find.byKey(ValueKey<String>('tag-preset-use-${preset.id}')));
    await settleAsync(tester, rounds: 50);
    expect(find.byType(TagPresetApplyScreen), findsOneWidget);
    await tester.tap(find.byKey(ValueKey<String>('tag-preset-work-${one.id}')));
    await tester.tap(find.byKey(ValueKey<String>('tag-preset-work-${two.id}')));
    await settleAsync(tester, rounds: 20);
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('tag-preset-affected-count')))
          .data,
      contains('2'),
    );

    await tester
        .tap(find.byKey(const ValueKey<String>('tag-preset-apply-local')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('tag-preset-local-save')));
    await settleAsync(tester, rounds: 50);

    expect(await tester.runAsync(() => _tagsOf(library, one.id!)),
        <String>['comfort read', 'Read', 'Favorite', 'Reread']);
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['slow burn', 'Read', 'Favorite', 'Reread']);

    // The tools screen shows the local history and Undo puts the tags back.
    await tester.pumpWidget(harness(const BookmarkTagToolsScreen()));
    await settleAsync(tester, rounds: 50);
    expect(
        find.byKey(const ValueKey<String>('tag-tools-rename')), findsOneWidget);
    final List<TagLocalHistoryEntry> local = (await tester.runAsync(() =>
        TagLocalHistoryStore.fromAppDatabase(library.database).history()))!;
    expect(local, hasLength(2));
    await tester.tap(
        find.byKey(ValueKey<String>('tag-tools-local-undo-${local.first.id}')));
    await settleAsync(tester, rounds: 60);
    expect(await tester.runAsync(() => _tagsOf(library, one.id!)),
        <String>['comfort read']);
    expect(await tester.runAsync(() => _tagsOf(library, two.id!)),
        <String>['slow burn']);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<void> _noWait(Duration duration) async {}
