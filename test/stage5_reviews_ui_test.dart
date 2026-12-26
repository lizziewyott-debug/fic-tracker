/// Stage 5 UI: category stars and notes on the review card, and managing
/// categories plus showing them on the Reviews screen.
library;

import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/reviews/reviews_screen.dart';
import 'package:fic_tracker/ui/work/work_review_card.dart';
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

  testWidgets('category stars, notes, a new category and read-again all save',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Work work;
    await tester.runAsync(() async {
      await openLibrary();
      final int id = await library.workDao.insert(
        const Work(title: 'A story to rate', ao3Id: 'stage5-1'),
      );
      work = Work(
        id: id,
        title: 'A story to rate',
        ao3Id: 'stage5-1',
      );
    });

    await tester.pumpWidget(harness(
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: WorkReviewCard(work: work),
        ),
      ),
    ));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('review-categories-toggle')));
    await settleAsync(tester, rounds: 30);
    await tester
        .tap(find.byKey(const ValueKey<String>('review-categories-toggle')));
    await tester.pump(const Duration(milliseconds: 300));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('review-category-plot')));

    final ReviewStore store = ReviewStore(library.settings);
    WorkReview? saved;
    // Four stars for Plot.
    await tester
        .tap(find.byKey(const ValueKey<String>('review-category-plot-star-4')));
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        saved = await store.forWork(work.id!);
      });
      if (saved?.ratingFor('plot') == 4) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved?.ratingFor('plot'), 4);

    // A note for Plot saves after the short wait.
    await tester.enterText(
      find.byKey(const ValueKey<String>('review-category-plot-note')),
      'Slow in the middle.',
    );
    await tester.pump(const Duration(milliseconds: 800));
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        saved = await store.forWork(work.id!);
      });
      if (saved?.noteFor('plot') == 'Slow in the middle.') {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved?.noteFor('plot'), 'Slow in the middle.');

    // Add my own category and give it five stars and a note.
    await tester.tap(find.byKey(const ValueKey<String>('review-add-category')));
    await waitFor(tester, find.byType(AlertDialog));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      'Pacing',
    );
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Save')));
    await waitFor(tester, find.text('Pacing'));
    await waitGone(tester, find.byType(AlertDialog));

    ReviewCategory? custom;
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        final List<ReviewCategory> all =
            await ReviewCategoryStore(library.settings).all();
        for (final ReviewCategory category in all) {
          if (category.name == 'Pacing') {
            custom = category;
          }
        }
      });
      if (custom != null) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(custom, isNotNull);
    await waitFor(tester,
        find.byKey(ValueKey<String>('review-category-${custom!.id}-star-5')));

    await tester.tap(
        find.byKey(ValueKey<String>('review-category-${custom!.id}-star-5')));
    await tester.enterText(
      find.byKey(ValueKey<String>('review-category-${custom!.id}-note')),
      'Fast ending.',
    );
    await tester.pump(const Duration(milliseconds: 800));
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        saved = await store.forWork(work.id!);
      });
      if (saved?.ratingFor(custom!.id) == 5 &&
          saved?.noteFor(custom!.id) == 'Fast ending.') {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved?.ratingFor(custom!.id), 5);
    expect(saved?.noteFor(custom!.id), 'Fast ending.');

    // Read-again rebuilds the review; the stars and notes must stay.
    await tester
        .tap(find.byKey(const ValueKey<String>('review-read-again-yes')));
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        saved = await store.forWork(work.id!);
      });
      if (saved?.readAgain == true) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved?.readAgain, isTrue);
    expect(saved?.ratingFor('plot'), 4);
    expect(saved?.noteFor('plot'), 'Slow in the middle.');
    expect(saved?.ratingFor(custom!.id), 5);
    expect(saved?.noteFor(custom!.id), 'Fast ending.');
  });

  testWidgets('the Reviews screen shows category stars and manages categories',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openLibrary();
      final int id = await library.workDao.insert(
        const Work(title: 'Reviewed fic', ao3Id: 'stage5-2'),
      );
      final ReviewCategory custom =
          (await ReviewCategoryStore(library.settings).add('Pacing'))!;
      await ReviewStore(library.settings).save(
        id,
        const WorkReview(verdict: ReviewVerdict.liked, liked: 'Warm.')
            .withCategoryRating('plot', 4)
            .withCategoryNote('plot', 'Tight middle.')
            .withCategoryRating(custom.id, 5),
      );
    });

    await tester.pumpWidget(harness(const ReviewsScreen()));
    await waitFor(tester,
        find.byKey(const ValueKey<String>('review-tile-category-plot')));
    await settleAsync(tester, rounds: 30);
    expect(find.textContaining('Plot 4/5'), findsOneWidget);
    expect(find.textContaining('Plot: Tight middle.'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('reviews-manage-categories')));
    await waitFor(
        tester, find.byKey(const ValueKey<String>('reviews-new-category')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(
      find.byKey(const ValueKey<String>('reviews-new-category')),
      'Dialogue',
    );
    await tester
        .tap(find.byKey(const ValueKey<String>('reviews-add-category')));
    await waitFor(tester, find.text('Dialogue'));

    ReviewCategory? added;
    for (int i = 0; i < 100; i++) {
      await tester.runAsync(() async {
        final List<ReviewCategory> all =
            await ReviewCategoryStore(library.settings).all();
        for (final ReviewCategory category in all) {
          if (category.name == 'Dialogue') {
            added = category;
          }
        }
      });
      if (added != null) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(added, isNotNull);
    await waitFor(tester,
        find.byKey(ValueKey<String>('reviews-delete-category-${added!.id}')));
    await tester.ensureVisible(
        find.byKey(ValueKey<String>('reviews-delete-category-${added!.id}')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
        find.byKey(ValueKey<String>('reviews-delete-category-${added!.id}')));
    await waitFor(tester,
        find.byKey(const ValueKey<String>('reviews-delete-category-yes')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester
        .tap(find.byKey(const ValueKey<String>('reviews-delete-category-yes')));
    await waitGone(tester,
        find.byKey(ValueKey<String>('reviews-category-row-${added!.id}')));
    await tester
        .tap(find.byKey(const ValueKey<String>('reviews-categories-close')));
    await settleAsync(tester, rounds: 40);

    final List<ReviewCategory> after = await tester.runAsync(
            () async => ReviewCategoryStore(library.settings).all()) ??
        <ReviewCategory>[];
    expect(after.any((ReviewCategory c) => c.name == 'Dialogue'), isFalse);
    expect(find.textContaining('Plot 4/5'), findsOneWidget);
  });
}
