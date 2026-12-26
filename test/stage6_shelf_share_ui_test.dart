/// Stage 6 UI: sharing a shelf as a previewed recommendation list.
library;

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/org/shelves_screen.dart';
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

String _preview(WidgetTester tester) {
  final SelectableText text = tester.widget<SelectableText>(
    find
        .descendant(
          of: find.byKey(const ValueKey<String>('shelf-share-preview')),
          matching: find.byType(SelectableText),
        )
        .first,
  );
  return text.data ?? '';
}

Work _work({
  required String title,
  required String ao3Id,
  required String fandom,
  String notes = '',
  int? rating,
}) =>
    Work(
      title: title,
      ao3Id: ao3Id,
      notes: notes.isEmpty ? null : notes,
      personalRating: rating,
      authors: <Author>[const Author(name: 'Mira Vale')],
      tags: <Tag>[
        Tag(name: fandom, kind: TagKind.fandom, position: 0),
        const Tag(name: 'Slow Burn', kind: TagKind.freeform, position: 1),
        const Tag(
            name: 'secret-shelf-tag', kind: TagKind.bookmark, position: 2),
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
        home: home,
      );

  testWidgets(
      'share screen previews safe text and adds private details only when ticked',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      final int id = await library.workDao.insert(_work(
        title: 'The Lantern Road',
        ao3Id: '12345',
        fandom: 'Harbour Lights',
        notes: 'my hidden note text',
        rating: 4,
      ));
      final OrgStore store = OrgStore(library.database, library.workDao);
      final int shelfId = await store.createShelf('Cozy Fics');
      await store.addToShelf(shelfId, id);
      await ReviewStore(library.settings).save(
        id,
        const WorkReview(
          verdict: ReviewVerdict.loved,
          readAgain: true,
          liked: 'lovely prose',
          ratings: <String, int>{'plot': 5},
        ),
      );
    });

    await tester.pumpWidget(harness(const ShelvesScreen()));
    await _waitFor(tester, find.byKey(const ValueKey<String>('shelf-row-1')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-1')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('shelf-share-preview')));
    await settleAsync(tester, rounds: 30);

    String text = _preview(tester);
    expect(text, contains('The Lantern Road'));
    expect(text, contains('by Mira Vale'));
    expect(text, contains('Harbour Lights'));
    expect(text, contains('Slow Burn'));
    expect(text, contains('https://archiveofourown.org/works/12345'));
    expect(text, isNot(contains('secret-shelf-tag')));
    expect(text, isNot(contains('my hidden note text')));
    expect(text, isNot(contains('lovely prose')));
    expect(text, isNot(contains('My rating')));
    expect(text, isNot(contains('My review')));
    expect(text, isNot(contains('My notes')));
    expect(text, isNot(contains('Plot: 5/5')));

    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-ratings')));
    await tester.pump();
    text = _preview(tester);
    expect(text, contains('My rating: 4/5'));
    expect(text, contains('Plot: 5/5'));
    expect(text, isNot(contains('lovely prose')));

    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-reviews')));
    await tester.pump();
    text = _preview(tester);
    expect(text, contains('My review'));
    expect(text, contains('Verdict: Loved it'));
    expect(text, contains('What I liked: lovely prose'));
    expect(text, isNot(contains('my hidden note text')));

    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-notes')));
    await tester.pump();
    text = _preview(tester);
    expect(text, contains('My notes: my hidden note text'));

    await tester
        .tap(find.byKey(const ValueKey<String>('shelf-share-format-html')));
    await tester.pump();
    text = _preview(tester);
    expect(text, contains('<!DOCTYPE html>'));
    expect(
        text,
        contains(
            '<a href="https://archiveofourown.org/works/12345">The Lantern Road</a>'));

    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform,
            (MethodCall call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-copy')));
    await tester.pump();
    await tester.pump();
    expect(
      calls.any((MethodCall call) =>
          call.method == 'Clipboard.setData' &&
          '${(call.arguments as Map<Object?, Object?>?)?['text'] ?? ''}'
              .contains('The Lantern Road')),
      isTrue,
    );
    expect(find.text('Copied to the clipboard.'), findsWidgets);
  });

  testWidgets('an empty shelf says so and cannot be copied',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      await openLibrary();
      final OrgStore store = OrgStore(library.database, library.workDao);
      await store.createShelf('Empty Shelf');
    });
    await tester.pumpWidget(harness(const ShelvesScreen()));
    await _waitFor(tester, find.byKey(const ValueKey<String>('shelf-row-1')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-1')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('shelf-share-empty')));
    await settleAsync(tester, rounds: 20);
    expect(find.byType(SelectableText), findsNothing);
    final FilledButton copy = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('shelf-share-copy')));
    expect(copy.onPressed, isNull);
  });

  testWidgets('a smart shelf shares the works its rules match',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insertMany(<Work>[
        _work(title: 'Matches Smart', ao3Id: '111', fandom: 'Harbour Lights'),
        _work(title: 'Other Fandom', ao3Id: '222', fandom: 'Sky Tales'),
      ]);
      final OrgStore store = OrgStore(library.database, library.workDao);
      await store.createShelf(
        'Smart Shelf',
        rules: const ShelfRules(fandom: 'Harbour Lights'),
      );
    });
    await tester.pumpWidget(harness(const ShelvesScreen()));
    await _waitFor(tester, find.byKey(const ValueKey<String>('shelf-row-1')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(const ValueKey<String>('shelf-share-1')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('shelf-share-preview')));
    await settleAsync(tester, rounds: 30);
    final String text = _preview(tester);
    expect(text, contains('Matches Smart'));
    expect(text, isNot(contains('Other Fandom')));
  });
}
