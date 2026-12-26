/// Stage 5: private review categories, stars and notes, and every export path.
library;

import 'package:fic_tracker/core/export/csv_export.dart';
import 'package:fic_tracker/core/export/export_rows.dart';
import 'package:fic_tracker/core/export/notes_export.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/reviews/review_export.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/share/share_file.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;

  setUp(() async {
    library = await TestLibrary.open();
  });

  tearDown(() async {
    await library.dispose();
  });

  Future<int> addWork(String title, {String author = 'Someone'}) {
    return library.workDao.insert(
      Work(
        title: title,
        workUrl: 'https://archiveofourown.org/works/1',
      ),
    );
  }

  group('review categories', () {
    test('built-in three stay first, and my own categories can be added',
        () async {
      final ReviewCategoryStore store = ReviewCategoryStore(library.settings);
      expect((await store.all()).map((ReviewCategory c) => c.id),
          <String>['plot', 'characters', 'prose']);

      final ReviewCategory? added = await store.add('  Pacing  ');
      expect(added, isNotNull);
      expect(added!.name, 'Pacing');
      expect(added.builtIn, isFalse);

      final List<ReviewCategory> all = await store.all();
      expect(all.length, 4);
      expect(all.last.name, 'Pacing');
    });

    test('empty and duplicate category names are refused', () async {
      final ReviewCategoryStore store = ReviewCategoryStore(library.settings);
      expect(await store.add('   '), isNull);
      expect(await store.add('Plot'), isNull);
      expect(await store.add('plot'), isNull);
      final ReviewCategory? custom = await store.add('Pacing');
      expect(await store.add('pacing'), isNull);
      expect(custom, isNotNull);
      expect((await store.all()).length, 4);
    });

    test('a custom category can be renamed, and the built-ins cannot',
        () async {
      final ReviewCategoryStore store = ReviewCategoryStore(library.settings);
      final ReviewCategory custom = (await store.add('Pacing'))!;
      expect(await store.rename(custom.id, 'Tension'), isTrue);
      expect((await store.all()).last.name, 'Tension');
      expect(await store.rename('plot', 'Story'), isFalse);
      expect(await store.rename(custom.id, 'Prose'), isFalse);
    });

    test('deleting my category clears its stars and notes from reviews',
        () async {
      final ReviewCategoryStore categories =
          ReviewCategoryStore(library.settings);
      final ReviewStore reviews = ReviewStore(library.settings);
      final int work = await addWork('A reviewed fic');
      final ReviewCategory custom = (await categories.add('Pacing'))!;
      await reviews.save(
        work,
        WorkReview(
          verdict: ReviewVerdict.liked,
          ratings: <String, int>{'plot': 4, custom.id: 5},
          notes: <String, String>{custom.id: 'Slow start.'},
        ),
      );
      expect((await reviews.forWork(work))!.ratingFor(custom.id), 5);

      expect(await categories.remove(custom.id), isTrue);
      final WorkReview? left = await reviews.forWork(work);
      expect(left, isNotNull);
      expect(left!.ratingFor('plot'), 4);
      expect(left.ratingFor(custom.id), isNull);
      expect(left.noteFor(custom.id), isEmpty);
      expect((await categories.all()).length, 3);
    });

    test('damaged category data falls back to the built-in three', () async {
      await library.settings.write(kReviewCategoriesKey, 'not json');
      final ReviewCategoryStore store = ReviewCategoryStore(library.settings);
      expect((await store.all()).length, 3);
      await library.settings.write(kReviewCategoriesKey, '{"a": 1}');
      expect((await store.all()).length, 3);
    });
  });

  group('review data', () {
    test('category stars and notes survive a save and a restart', () async {
      final ReviewStore store = ReviewStore(library.settings);
      final int id = await addWork('A story with stars');
      await store.save(
        id,
        const WorkReview(
          ratings: <String, int>{'plot': 4, 'prose': 5},
          notes: <String, String>{'plot': 'Tight middle.', 'prose': 'Lovely.'},
        ),
      );
      final WorkReview? back = await ReviewStore(library.settings).forWork(id);
      expect(back, isNotNull);
      expect(back!.ratingFor('plot'), 4);
      expect(back.ratingFor('prose'), 5);
      expect(back.noteFor('plot'), 'Tight middle.');
      expect(back.noteFor('prose'), 'Lovely.');
      expect(back.hasContent, isTrue);
    });

    test('an old review without category fields still reads', () {
      final WorkReview old = WorkReview.fromJson(<String, Object?>{
        'verdict': 'loved',
        'readAgain': true,
        'liked': 'The tea.',
        'notWorked': 'The shouting.',
      });
      expect(old.verdict, ReviewVerdict.loved);
      expect(old.readAgain, isTrue);
      expect(old.liked, 'The tea.');
      expect(old.ratings, isEmpty);
      expect(old.notes, isEmpty);
      expect(old.hasContent, isTrue);
    });

    test('bad star values and blank notes are ignored when reading', () {
      final WorkReview review = WorkReview.fromJson(<String, Object?>{
        'ratings': <String, Object?>{'plot': 9, 'prose': 3, 'characters': 'x'},
        'notes': <String, Object?>{'plot': '   ', 'prose': 'Good.'},
      });
      expect(review.ratings, <String, int>{'prose': 3});
      expect(review.notes, <String, String>{'prose': 'Good.'});
    });

    test('rating changes clear cleanly and notes can be removed', () {
      const WorkReview empty = WorkReview();
      final WorkReview one =
          empty.withCategoryRating('plot', 4).withCategoryNote('plot', 'Nice.');
      expect(one.ratingFor('plot'), 4);
      expect(one.noteFor('plot'), 'Nice.');
      final WorkReview cleared =
          one.withCategoryRating('plot', null).withCategoryNote('plot', '  ');
      expect(cleared.ratings, isEmpty);
      expect(cleared.notes, isEmpty);
      expect(cleared.hasContent, isFalse);
    });

    test('search also finds my category notes', () async {
      final ReviewStore store = ReviewStore(library.settings);
      final int id = await addWork('A quiet story');
      await store.save(
        id,
        const WorkReview(
          ratings: <String, int>{'prose': 5},
          notes: <String, String>{'prose': 'The lighthouse sentence.'},
        ),
      );
      final List<ReviewEntry> entries =
          reviewEntries(await library.workDao.all(), await store.all());
      expect(filterReviews(entries, search: 'lighthouse').length, 1);
      expect(filterReviews(entries, search: 'nothing').length, 0);
    });
  });

  group('exports include category stars and notes', () {
    test('reviews CSV has columns for built-in and custom categories',
        () async {
      final ReviewCategoryStore categories =
          ReviewCategoryStore(library.settings);
      final ReviewCategory custom = (await categories.add('Pacing'))!;
      final ReviewStore store = ReviewStore(library.settings);
      final int id = await addWork('A story, with a comma');
      await store.save(
        id,
        const WorkReview(
          verdict: ReviewVerdict.liked,
          liked: 'Kind, and funny.',
        )
            .withCategoryRating('plot', 4)
            .withCategoryNote('plot', 'Tight.')
            .withCategoryRating(custom.id, 5),
      );
      final String csv = reviewsCsv(
        reviewEntries(await library.workDao.all(), await store.all()),
        categories: await categories.all(),
      );
      final List<String> lines =
          csv.split('\r\n').where((String line) => line.isNotEmpty).toList();
      expect(lines.length, 2);
      expect(lines.first, contains('Plot stars,Plot note,Characters stars'));
      expect(lines.first, contains('Pacing stars,Pacing note'));
      expect(lines[1], contains('4'));
      expect(lines[1], contains('Tight.'));
      expect(lines[1], contains('5'));
    });

    test('library CSV and rows carry category ratings and notes', () async {
      final ReviewStore store = ReviewStore(library.settings);
      final int id = await addWork('One fic');
      await store.save(
        id,
        const WorkReview()
            .withCategoryRating('characters', 3)
            .withCategoryNote('characters', 'Strong cast.'),
      );
      final List<Work> works = await library.workDao.all();
      final Map<int, WorkReview> reviews = await store.all();
      final List<List<ExportCell>> rows = exportRows(works, reviews: reviews);
      expect(rows.single.length, kExportHeaders.length);
      expect(rows.single[kExportHeaders.indexOf('Category ratings')].text,
          'Characters: 3/5');
      expect(rows.single[kExportHeaders.indexOf('Category notes')].text,
          'Characters: Strong cast.');
      final String csv = csvFor(works, reviews: reviews);
      expect(csv, contains('Characters: 3/5'));
      expect(csv, contains('Characters: Strong cast.'));
    });

    test('notes and reviews export includes category data as Markdown and CSV',
        () async {
      final ReviewCategoryStore categories =
          ReviewCategoryStore(library.settings);
      final ReviewCategory custom = (await categories.add('Pacing'))!;
      final int id = await addWork('A marked fic');
      await ReviewStore(library.settings).save(
        id,
        const WorkReview(verdict: ReviewVerdict.fine)
            .withCategoryRating('plot', 4)
            .withCategoryNote(custom.id, 'Slow start.'),
      );
      final NotesExporter exporter = NotesExporter(
        database: library.database,
        settings: library.settings,
        works: library.workDao,
        reader: ReaderStore.fromAppDatabase(library.database),
      );
      final NotesExportResult markdown = await exporter.build(
        const NotesExportRequest(
          format: NotesExportFormat.markdown,
          scope: NotesExportScope.everything,
          includeReviews: true,
        ),
      );
      expect(markdown.text, contains('- Plot: 4/5'));
      expect(markdown.text, contains('- Pacing: Slow start.'));

      final NotesExportResult csv = await exporter.build(
        const NotesExportRequest(
          format: NotesExportFormat.csv,
          scope: NotesExportScope.everything,
          includeReviews: true,
        ),
      );
      expect(csv.text, contains('Plot: 4/5'));
      expect(csv.text, contains('Pacing: Slow start.'));
    });

    test('share files keep category stars and old files still open', () {
      const Work work = Work(
        id: 1,
        title: 'Shared story',
        ao3Id: '123',
        workUrl: 'https://archiveofourown.org/works/123',
      );
      final String text = shareFileJson(
        works: <Work>[work],
        fields: <ShareField>{ShareField.title, ShareField.review},
        reviews: <int, WorkReview>{
          1: const WorkReview(verdict: ReviewVerdict.liked)
              .withCategoryRating('plot', 5)
              .withCategoryNote('plot', 'Very tight.'),
        },
      );
      final ShareEntry entry = decodeShareFile(text).entries.single;
      expect(entry.review, isNotNull);
      expect(entry.review!.toReview().ratingFor('plot'), 5);
      expect(entry.review!.toReview().noteFor('plot'), 'Very tight.');

      final ShareEntry old = ShareEntry.fromJson(<String, Object?>{
        'title': 'Old story',
        'review': <String, Object?>{
          'verdict': 'liked',
          'liked': 'Warm.',
        },
      });
      expect(old.review!.toReview().liked, 'Warm.');
      expect(old.review!.toReview().ratings, isEmpty);
    });
  });

  test('review data, categories and challenges are shared sync settings', () {
    expect(SyncFile.isSharedSetting('work.reviews'), isTrue);
    expect(SyncFile.isSharedSetting('review.categories'), isTrue);
    expect(SyncFile.isSharedSetting('reading.challenges'), isTrue);
    expect(SyncFile.isSharedSetting('reader.settings'), isTrue);
  });
}
