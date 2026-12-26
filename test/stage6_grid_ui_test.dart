/// Stage 6 UI: the library cover grid on wide and phone windows.
library;

import 'package:fic_tracker/core/library/cover_color.dart';
import 'package:fic_tracker/core/library/library_display.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:fic_tracker/ui/library/work_cover_card.dart';
import 'package:fic_tracker/ui/library/work_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

Work _work({
  required String title,
  required String ao3Id,
  List<String> fandoms = const <String>[],
  List<String> authors = const <String>[],
}) =>
    Work(
      title: title,
      ao3Id: ao3Id,
      authors: <Author>[for (final String name in authors) Author(name: name)],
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

  testWidgets('cover grid shows fandom covers, groups and keyboard selection',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insertMany(<Work>[
        _work(
          title: 'Sea One',
          ao3Id: '111',
          fandoms: <String>['Sea Tales'],
          authors: <String>['Zed'],
        ),
        _work(
          title: 'Sea Two',
          ao3Id: '222',
          fandoms: <String>['Sea Tales'],
          authors: <String>['Zed'],
        ),
        _work(
          title: 'Sky One',
          ao3Id: '333',
          fandoms: <String>['Sky Tales'],
          authors: <String>['Amy'],
        ),
      ]);
    });

    await tester.pumpWidget(harness(const LibraryScreen()));
    await _waitFor(tester, find.byType(WorkRow));
    await settleAsync(tester, rounds: 40);

    await tester.tap(find.byKey(const ValueKey<String>('library-display')));
    await _waitFor(tester, find.byKey(const ValueKey<String>('view-grid')));
    await tester.tap(find.byKey(const ValueKey<String>('view-grid')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('library-display-done')));
    await _waitFor(tester, find.byType(WorkCoverCard));
    await settleAsync(tester, rounds: 30);

    expect(find.byType(WorkRow), findsNothing);
    expect(find.byType(WorkCoverCard), findsNWidgets(3));

    final WorkCoverCard firstCard =
        tester.widget<WorkCoverCard>(find.byType(WorkCoverCard).first);
    final String fandom = firstCard.work.fandoms.first.name;
    final ColoredBox cover = tester.widget<ColoredBox>(
      find
          .descendant(
              of: find.byType(WorkCoverCard).first,
              matching: find.byType(ColoredBox))
          .first,
    );
    expect(cover.color, coverColorForFandom(fandom));

    final Semantics semantics = tester.widget<Semantics>(
      find
          .descendant(
              of: find.byType(WorkCoverCard).first,
              matching: find.byType(Semantics))
          .first,
    );
    expect(semantics.properties.label, contains(firstCard.work.title));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      tester.widget<WorkCoverCard>(find.byType(WorkCoverCard).at(0)).selected,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      tester.widget<WorkCoverCard>(find.byType(WorkCoverCard).at(1)).selected,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey<String>('library-display')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('group-by-fandom')));
    await tester.tap(find.byKey(const ValueKey<String>('group-by-fandom')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('library-display-done')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('library-group-Sea Tales')));
    await settleAsync(tester, rounds: 30);
    expect(find.byKey(const ValueKey<String>('library-group-Sea Tales')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('library-group-Sky Tales')),
        findsOneWidget);
    expect(find.byType(WorkCoverCard), findsNWidgets(3));

    final LibraryDisplay saved = await tester.runAsync(
            () => LibraryDisplayStore(library.settings).loadDisplay()) ??
        const LibraryDisplay();
    expect(saved.view, LibraryView.grid);
    expect(saved.groupBy, LibraryGroupBy.fandom);
  });

  testWidgets('cover grid fits a phone window with no overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await LibraryDisplayStore(library.settings)
          .saveDisplay(const LibraryDisplay(view: LibraryView.grid));
      await library.workDao.insertMany(<Work>[
        _work(
          title: 'A Long Phone Title That Still Fits',
          ao3Id: '444',
          fandoms: <String>['Sea Tales'],
          authors: <String>['Zed'],
        ),
        _work(
          title: 'Second Fic',
          ao3Id: '555',
          fandoms: <String>['Sky Tales'],
          authors: <String>['Amy'],
        ),
      ]);
    });

    await tester.pumpWidget(harness(const LibraryScreen()));
    await _waitFor(tester, find.byType(WorkCoverCard));
    await settleAsync(tester, rounds: 40);
    expect(find.byType(WorkCoverCard), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
