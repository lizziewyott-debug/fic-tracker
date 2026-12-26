/// Stage 4 UI: library display dialog, saved layouts, quick filters, saved
/// filters and remembered sort/filter per screen.
library;

import 'package:fic_tracker/core/library/library_display.dart';
import 'package:fic_tracker/core/library/library_screen_prefs.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:fic_tracker/ui/library/work_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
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

Future<void> _waitGone(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder to go');
}

int _countValue(WidgetTester tester) {
  final Text text = tester.widget<Text>(find.byKey(const Key('library-count')));
  return int.parse((text.data ?? '0').split(' ').first);
}

Future<void> _waitCount(WidgetTester tester, bool Function(int n) done,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (find.byKey(const Key('library-count')).evaluate().isNotEmpty &&
        done(_countValue(tester))) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Count stayed at ${_countValue(tester)}');
}

Work _work({
  required String title,
  List<String> fandoms = const <String>[],
  List<String> authors = const <String>[],
  ReadingStatus reading = ReadingStatus.unread,
  WorkStatus status = WorkStatus.finished,
  bool favorite = false,
  bool downloaded = false,
  bool deleted = false,
  int? words,
}) =>
    Work(
      title: title,
      ao3Id: 'ao3-${title.hashCode}',
      readingStatus: reading,
      workStatus: status,
      isFavorite: favorite,
      isDownloaded: downloaded,
      isDeletedOnAo3: deleted,
      wordCount: words,
      authors: <Author>[
        for (final String name in authors) Author(name: name),
      ],
      tags: <Tag>[
        for (int i = 0; i < fandoms.length; i++)
          Tag(name: fandoms[i], kind: TagKind.fandom, position: i),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  Future<void> openLibrary() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  }

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  Widget harness(Widget home) => testApp(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        themes: themes,
        libraryRevision: revision,
        rootFolder: library.directory.path,
        appVersion: 'test',
        home: Scaffold(body: home),
      );

  testWidgets('display dialog sets compact rows, grouping and a saved layout',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insertMany(<Work>[
        _work(
            title: 'Sea One',
            fandoms: <String>['Sea Tales'],
            authors: <String>['Zed']),
        _work(
            title: 'Sea Two',
            fandoms: <String>['Sea Tales'],
            authors: <String>['Zed']),
        _work(
            title: 'Sky One',
            fandoms: <String>['Sky Tales'],
            authors: <String>['Amy']),
      ]);
    });

    await tester.pumpWidget(harness(const LibraryScreen()));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 40);

    await tester.tap(find.byKey(const ValueKey<String>('library-display')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('row-size-compact')));
    await tester.tap(find.byKey(const ValueKey<String>('row-size-compact')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('group-by-fandom')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('save-layout')));
    await _waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, 'Compact by fandom');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _waitGone(tester, find.widgetWithText(FilledButton, 'Save'));
    await settleAsync(tester, rounds: 30);
    await _waitFor(tester, find.text('Compact by fandom'));

    await tester
        .tap(find.byKey(const ValueKey<String>('library-display-done')));
    await _waitGone(
        tester, find.byKey(const ValueKey<String>('library-display-done')));
    await settleAsync(tester, rounds: 30);

    final WorkRow firstRow = tester.widget<WorkRow>(find.byType(WorkRow).first);
    expect(firstRow.rowSize, LibraryRowSize.compact);
    expect(find.byKey(const ValueKey<String>('library-group-Sea Tales')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('library-group-Sky Tales')),
        findsOneWidget);

    final LibraryDisplay savedDisplay = await tester.runAsync(
            () => LibraryDisplayStore(library.settings).loadDisplay()) ??
        const LibraryDisplay();
    expect(savedDisplay.rowSize, LibraryRowSize.compact);
    expect(savedDisplay.groupBy, LibraryGroupBy.fandom);
    final List<SavedLibraryLayout> layouts = await tester.runAsync(
            () => LibraryDisplayStore(library.settings).loadLayouts()) ??
        <SavedLibraryLayout>[];
    expect(layouts.single.name, 'Compact by fandom');
    expect(layouts.single.rowSize, LibraryRowSize.compact);
    expect(layouts.single.groupBy, LibraryGroupBy.fandom);

    // Put grouping back to none and apply the saved layout again.
    await tester.tap(find.byKey(const ValueKey<String>('library-display')));
    await _waitFor(tester, find.byKey(const ValueKey<String>('group-by-none')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey<String>('group-by-none')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester
        .tap(find.byKey(const ValueKey<String>('library-display-done')));
    await _waitGone(
        tester, find.byKey(const ValueKey<String>('library-display-done')));
    await settleAsync(tester, rounds: 30);
    await _waitGone(
        tester, find.byKey(const ValueKey<String>('library-group-Sea Tales')));

    await tester.tap(find.byKey(const ValueKey<String>('library-display')));
    await _waitFor(tester,
        find.byKey(ValueKey<String>('apply-layout-${layouts.single.id}')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester
        .tap(find.byKey(ValueKey<String>('apply-layout-${layouts.single.id}')));
    await settleAsync(tester, rounds: 30);
    expect(find.byKey(const ValueKey<String>('library-group-Sea Tales')),
        findsOneWidget);
    expect(tester.widget<WorkRow>(find.byType(WorkRow).first).rowSize,
        LibraryRowSize.compact);
  });

  testWidgets('quick filters are one tap and saved filters come back',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insertMany(<Work>[
        _work(title: 'Plain', reading: ReadingStatus.unread),
        _work(
            title: 'WIP fic',
            reading: ReadingStatus.rereading,
            status: WorkStatus.wip),
        _work(
            title: 'Downloaded fic',
            reading: ReadingStatus.toBeRead,
            downloaded: true),
        _work(title: 'Fav fic', reading: ReadingStatus.read, favorite: true),
        _work(title: 'Gone fic', reading: ReadingStatus.unread, deleted: true),
      ]);
    });

    await tester.pumpWidget(harness(const LibraryScreen()));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 40);
    await _waitCount(tester, (int n) => n == 4);

    Future<void> checkChip(String key, String title) async {
      final Finder chip = find.byKey(ValueKey<String>(key));
      await tester.tap(chip);
      await _waitCount(tester, (int n) => n == 1);
      expect(find.text(title), findsOneWidget);
      await tester.tap(chip);
      await _waitCount(tester, (int n) => n == 4);
    }

    await checkChip('quick-filter-unread', 'Plain');
    await checkChip('quick-filter-wip', 'WIP fic');
    await checkChip('quick-filter-downloaded', 'Downloaded fic');
    await checkChip('quick-filter-favorites', 'Fav fic');
    await checkChip('quick-filter-gone', 'Gone fic');

    // Save the favourites filter and use it again from one tap.
    await tester
        .tap(find.byKey(const ValueKey<String>('quick-filter-favorites')));
    await _waitCount(tester, (int n) => n == 1);
    await tester.tap(find.byKey(const ValueKey<String>('quick-filter-save')));
    await _waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, 'My favs');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _waitFor(tester, find.widgetWithText(FilterChip, 'My favs'));
    await settleAsync(tester, rounds: 30);

    await tester
        .tap(find.byKey(const ValueKey<String>('quick-filter-favorites')));
    await _waitCount(tester, (int n) => n == 4);
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'My favs'));
    await tester.tap(find.widgetWithText(FilterChip, 'My favs'));
    await _waitCount(tester, (int n) => n == 1);
    expect(find.text('Fav fic'), findsOneWidget);
  });

  testWidgets('sort and filters are remembered for each screen id',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insertMany(<Work>[
        _work(title: 'Done fic'),
        _work(title: 'WIP fic', status: WorkStatus.wip),
        _work(title: 'Fav fic', favorite: true),
      ]);
    });

    await tester.pumpWidget(harness(
      LibraryScreen(key: UniqueKey(), screenId: 'library.all'),
    ));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 40);
    await _waitCount(tester, (int n) => n == 3);

    await tester.tap(find.byKey(const ValueKey<String>('quick-filter-wip')));
    await _waitCount(tester, (int n) => n == 1);
    expect(find.text('WIP fic'), findsOneWidget);
    await settleAsync(tester, rounds: 50);

    final WorkQuery? stored = await tester.runAsync<WorkQuery?>(
        () => LibraryScreenPrefsStore(library.settings).load('library.all'));
    expect(stored?.workStatuses, <WorkStatus>{WorkStatus.wip});

    // Open the screen again: the remembered WIP filter comes back.
    await tester.pumpWidget(harness(
      LibraryScreen(key: UniqueKey(), screenId: 'library.all'),
    ));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 60);
    await _waitCount(tester, (int n) => n == 1);
    expect(find.text('WIP fic'), findsOneWidget);

    // A different screen keeps its own starting filter.
    await tester.pumpWidget(harness(
      LibraryScreen(
        key: UniqueKey(),
        screenId: 'library.favorites',
        initialQuery: const WorkQuery(favoritesOnly: true),
      ),
    ));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 60);
    await _waitCount(tester, (int n) => n == 1);
    expect(find.text('Fav fic'), findsOneWidget);
  });
}
