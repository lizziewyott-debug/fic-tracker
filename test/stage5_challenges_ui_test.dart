/// Stage 5 UI: custom challenges on the Goals screen, with progress bars,
/// adding, editing and deleting.
library;

import 'package:fic_tracker/core/main_screens/challenges.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/goals/goals_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> waitFor(WidgetTester tester, Finder finder,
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

Future<void> waitGone(WidgetTester tester, Finder finder,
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

  testWidgets('add a fandom challenge and a word challenge, then delete one',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final int year = DateTime.now().year;
    await tester.runAsync(() async {
      await openLibrary();
      await library.workDao.insert(
        Work(
          title: 'New fandom one',
          wordCount: 50000,
          readingStatus: ReadingStatus.read,
          dateFinished: DateTime(year, 2, 1),
          tags: const <Tag>[
            Tag(name: 'New Fandom', kind: TagKind.fandom),
          ],
        ),
      );
      await library.workDao.insert(
        Work(
          title: 'New fandom two',
          wordCount: 70000,
          readingStatus: ReadingStatus.read,
          dateFinished: DateTime(year, 3, 1),
          tags: const <Tag>[
            Tag(name: 'New Fandom', kind: TagKind.fandom),
          ],
        ),
      );
      await library.workDao.insert(
        Work(
          title: 'Other fandom',
          wordCount: 30000,
          readingStatus: ReadingStatus.read,
          dateFinished: DateTime(year, 4, 1),
          tags: const <Tag>[
            Tag(name: 'Other', kind: TagKind.fandom),
          ],
        ),
      );
    });

    await tester.pumpWidget(harness(const GoalsScreen()));
    await waitFor(tester, find.byKey(const ValueKey<String>('challenges-add')));
    await settleAsync(tester, rounds: 40);
    expect(find.text('No challenges yet. Add one to see your progress here.'),
        findsOneWidget);

    // Challenge one: 10 fics from New Fandom.
    await tester.tap(find.byKey(const ValueKey<String>('challenges-add')));
    await waitFor(tester, find.byKey(const ValueKey<String>('challenge-name')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(find.byKey(const ValueKey<String>('challenge-name')),
        'Ten new fandom fics');
    await tester.tap(find.byKey(const ValueKey<String>('challenge-kind')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Fics from a fandom').last);
    await tester.pump(const Duration(milliseconds: 350));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('challenge-fandom')));
    await tester.enterText(
        find.byKey(const ValueKey<String>('challenge-fandom')), 'New Fandom');
    await tester.enterText(
        find.byKey(const ValueKey<String>('challenge-target')), '10');
    await tester.tap(find.byKey(const ValueKey<String>('challenge-save')));
    await waitGone(
        tester, find.byKey(const ValueKey<String>('challenge-name')));
    await waitFor(tester, find.text('Ten new fandom fics'));
    await waitFor(tester, find.textContaining('2 of 10 fics from New Fandom'));

    final SemanticsHandle semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Ten new fandom fics')), findsWidgets);
    semantics.dispose();

    // Challenge two: 200000 words. 150000 words are done.
    await tester.tap(find.byKey(const ValueKey<String>('challenges-add')));
    await waitFor(tester, find.byKey(const ValueKey<String>('challenge-name')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(
        find.byKey(const ValueKey<String>('challenge-name')), 'Write words');
    await tester.tap(find.byKey(const ValueKey<String>('challenge-kind')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Words').last);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(
        find.byKey(const ValueKey<String>('challenge-target')), '200000');
    await tester.tap(find.byKey(const ValueKey<String>('challenge-save')));
    await waitGone(
        tester, find.byKey(const ValueKey<String>('challenge-name')));
    await waitFor(tester, find.text('Write words'));
    await waitFor(tester, find.textContaining('150000 of 200000 words'));

    List<ReadingChallenge> stored = await tester
            .runAsync(() async => ChallengesStore(library.settings).all()) ??
        <ReadingChallenge>[];
    expect(stored.length, 2);
    final ReadingChallenge words = stored
        .firstWhere((ReadingChallenge c) => c.kind == ChallengeKind.words);
    expect(words.target, 200000);

    // Edit the fandom challenge target to 4 and check the new progress line.
    final ReadingChallenge fandom = stored
        .firstWhere((ReadingChallenge c) => c.kind == ChallengeKind.fandom);
    await tester.ensureVisible(
        find.byKey(ValueKey<String>('challenge-edit-${fandom.id}')));
    await tester
        .tap(find.byKey(ValueKey<String>('challenge-edit-${fandom.id}')));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('challenge-target')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(
        find.byKey(const ValueKey<String>('challenge-target')), '4');
    await tester.tap(find.byKey(const ValueKey<String>('challenge-save')));
    await waitGone(
        tester, find.byKey(const ValueKey<String>('challenge-target')));
    await waitFor(tester, find.textContaining('2 of 4 fics from New Fandom'));

    // Delete the word challenge, keeping the fandom one.
    await tester.ensureVisible(
        find.byKey(ValueKey<String>('challenge-delete-${words.id}')));
    await tester
        .tap(find.byKey(ValueKey<String>('challenge-delete-${words.id}')));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('challenge-delete-yes')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester
        .tap(find.byKey(const ValueKey<String>('challenge-delete-yes')));
    await waitGone(tester, find.text('Write words'));
    await settleAsync(tester, rounds: 30);

    stored = await tester
            .runAsync(() async => ChallengesStore(library.settings).all()) ??
        <ReadingChallenge>[];
    expect(stored.length, 1);
    expect(stored.single.kind, ChallengeKind.fandom);
    expect(find.text('Ten new fandom fics'), findsOneWidget);
  });
}
