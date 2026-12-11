/// Tests for my own reviews: the store, the list, the search, the filter and
/// the two export paths.
library;

import 'package:fic_tracker/core/export/csv_export.dart';
import 'package:fic_tracker/core/export/export_rows.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reviews/review_export.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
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
      Work(title: title, workUrl: 'https://archiveofourown.org/works/1'),
    );
  }

  test('a review is kept per work, and the other works stay clean', () async {
    final ReviewStore store = ReviewStore(library.settings);
    expect(await store.forWork(1), isNull);

    await store.save(
      1,
      const WorkReview(
        verdict: ReviewVerdict.loved,
        readAgain: true,
        liked: 'Slow and quiet.',
        writtenAt: null,
      ),
    );
    await store.save(
      2,
      const WorkReview(verdict: ReviewVerdict.notForMe, notWorked: 'Too fast.'),
    );

    final Map<int, WorkReview> all = await store.all();
    expect(all.length, 2);
    expect(all[1]!.verdict, ReviewVerdict.loved);
    expect(all[1]!.readAgain, isTrue);
    expect(all[1]!.liked, 'Slow and quiet.');
    expect(all[2]!.verdict, ReviewVerdict.notForMe);
    expect(all[2]!.liked, isEmpty);
  });

  test('a review with nothing in it is not kept', () async {
    final ReviewStore store = ReviewStore(library.settings);
    await store.save(1, const WorkReview(verdict: ReviewVerdict.liked));
    expect(await store.forWork(1), isNotNull);

    await store.save(1, const WorkReview(liked: '   '));
    expect(await store.forWork(1), isNull);
    expect(await store.all(), isEmpty);
  });

  test(
      'a review survives a damaged line and a work with no review is left '
      'out of the list', () async {
    await library.settings.write(kWorkReviewsKey, 'not json at all');
    final ReviewStore store = ReviewStore(library.settings);
    expect(await store.all(), isEmpty);

    final int withReview = await addWork('A story I loved');
    final int quiet = await addWork('A story I never wrote about');
    await store.save(
      withReview,
      WorkReview(
        verdict: ReviewVerdict.loved,
        liked: 'The ending.',
        writtenAt: DateTime(2026, 12, 1),
      ),
    );

    final List<Work> works = await library.workDao.all();
    final List<ReviewEntry> entries = reviewEntries(works, await store.all());
    expect(entries.length, 1);
    expect(entries.single.work.id, withReview);
    expect(entries.map((ReviewEntry e) => e.work.id), isNot(contains(quiet)));
  });

  test('reviews are newest first, and a review with no date comes last',
      () async {
    final ReviewStore store = ReviewStore(library.settings);
    final int old = await addWork('Old');
    final int newer = await addWork('Newer');
    final int undated = await addWork('Undated');
    await store.save(
        old,
        WorkReview(
            verdict: ReviewVerdict.fine, writtenAt: DateTime(2026, 1, 1)));
    await store.save(
        newer,
        WorkReview(
            verdict: ReviewVerdict.liked, writtenAt: DateTime(2026, 12, 1)));
    await store.save(undated, const WorkReview(liked: 'No date on this one.'));

    final List<ReviewEntry> entries =
        reviewEntries(await library.workDao.all(), await store.all());
    expect(
        entries.map((ReviewEntry e) => e.work.id), <int>[newer, old, undated]);
  });

  test(
      'the search looks at the title, the author and my words, and the '
      'verdict filter narrows the list', () async {
    final ReviewStore store = ReviewStore(library.settings);
    final int a = await addWork('Quiet Harbour');
    final int b = await addWork('Loud Mountain');
    await store.save(
        a, const WorkReview(verdict: ReviewVerdict.loved, liked: 'The tea.'));
    await store.save(
        b,
        const WorkReview(
            verdict: ReviewVerdict.notForMe, notWorked: 'The shouting.'));

    final List<ReviewEntry> all =
        reviewEntries(await library.workDao.all(), await store.all());
    expect(filterReviews(all, search: 'harbour').length, 1);
    expect(filterReviews(all, search: 'tea').single.work.id, a);
    expect(filterReviews(all, search: 'shouting').single.work.id, b);
    expect(
      filterReviews(all, verdicts: <ReviewVerdict>{ReviewVerdict.loved})
          .single
          .work
          .id,
      a,
    );
    expect(
        filterReviews(all, verdicts: ReviewVerdict.values.toSet()).length, 2);
    expect(filterReviews(all, search: 'nothing here'), isEmpty);
  });

  test(
      'the library CSV carries my review, and a work with no review has '
      'blank cells', () async {
    final ReviewStore store = ReviewStore(library.settings);
    final int reviewed = await addWork('A review');
    await addWork('No review');
    await store.save(
      reviewed,
      WorkReview(
        verdict: ReviewVerdict.loved,
        readAgain: false,
        liked: 'Warm, and slow.',
        notWorked: 'One odd chapter.',
        writtenAt: DateTime(2026, 12, 5),
      ),
    );
    final Map<int, WorkReview> reviews = await store.all();
    final List<List<ExportCell>> rows =
        exportRows(await library.workDao.all(), reviews: reviews);
    expect(rows.length, 2);
    expect(
        rows.every((List<ExportCell> r) => r.length == kExportHeaders.length),
        isTrue);

    final int verdictAt = kExportHeaders.indexOf('My verdict');
    final int againAt = kExportHeaders.indexOf('Read again?');
    final int likedAt = kExportHeaders.indexOf('What I liked');
    final int writtenAt = kExportHeaders.indexOf('Review written');
    expect(rows[0][verdictAt].text, 'Loved it');
    expect(rows[0][againAt].text, 'No');
    expect(rows[0][likedAt].text, 'Warm, and slow.');
    expect(rows[0][writtenAt].text, '2026-12-05');
    expect(rows[1][verdictAt].text, isEmpty);
    expect(rows[1][likedAt].text, isEmpty);

    final String csv = csvFor(await library.workDao.all(), reviews: reviews);
    expect(csv.contains('Warm, and slow.'), isTrue);
  });

  test('the reviews file has one row per review and quotes my commas',
      () async {
    final ReviewStore store = ReviewStore(library.settings);
    final int id = await addWork('A story, with a comma');
    await store.save(
      id,
      WorkReview(
        verdict: ReviewVerdict.liked,
        readAgain: true,
        liked: 'Kind, and funny.',
        writtenAt: DateTime(2026, 12, 6),
      ),
    );
    final String csv = reviewsCsv(
      reviewEntries(await library.workDao.all(), await store.all()),
    );
    expect(csv.startsWith('\uFEFF'), isTrue);
    final List<String> lines =
        csv.split('\r\n').where((String line) => line.isNotEmpty).toList();
    expect(lines.length, 2);
    expect(lines.first.contains('My verdict'), isTrue);
    expect(lines[1].contains('"A story, with a comma"'), isTrue);
    expect(lines[1].contains('"Kind, and funny."'), isTrue);
    expect(lines[1].contains('Yes'), isTrue);
  });

  test(
      'the first line of a review is one line, and a read again answer says '
      'what it means', () {
    const WorkReview review = WorkReview(
      verdict: ReviewVerdict.fine,
      readAgain: true,
      liked: 'First line.\nSecond line.',
    );
    expect(review.firstLine, 'First line. Second line.');
    expect(review.readAgainLabel, 'I would read it again');
    expect(const WorkReview().readAgainLabel, isEmpty);
    expect(const WorkReview().hasContent, isFalse);
    expect(const WorkReview(verdict: ReviewVerdict.loved).hasContent, isTrue);
  });
}
