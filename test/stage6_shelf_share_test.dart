/// Stage 6 core: shelf recommendation lists in Markdown and HTML.
library;

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/share/shelf_list.dart';
import 'package:fic_tracker/core/share/shelf_recommendation.dart';
import 'package:flutter_test/flutter_test.dart';

/// All names and texts are made up.
const Shelf _shelf = Shelf(id: 7, name: 'Cozy Fics', position: 0);

Work _work({
  int? id = 1,
  String title = 'The Lantern Road',
  String author = 'Mira Vale',
  String ao3Id = '12345',
  String url = '',
  String notes = '',
  int? rating,
  List<Tag> extraTags = const <Tag>[],
}) =>
    Work(
      id: id,
      ao3Id: ao3Id,
      workUrl: url.isEmpty ? null : url,
      title: title,
      notes: notes,
      personalRating: rating,
      authors: <Author>[if (author.isNotEmpty) Author(name: author)],
      tags: <Tag>[
        const Tag(name: 'Harbour Lights', kind: TagKind.fandom),
        const Tag(name: 'Mira & Toma', kind: TagKind.relationship),
        const Tag(name: 'Slow Burn', kind: TagKind.freeform),
        ...extraTags,
      ],
    );

const WorkReview _review = WorkReview(
  verdict: ReviewVerdict.loved,
  readAgain: true,
  liked: 'lovely prose',
  notWorked: 'slow middle',
  ratings: <String, int>{'plot': 5, 'custom-1': 4},
  notes: <String, String>{'plot': 'strong plot note'},
);

const List<ReviewCategory> _categories = <ReviewCategory>[
  ...kBuiltInReviewCategories,
  ReviewCategory(id: 'custom-1', name: 'World building'),
];

void main() {
  group('safe defaults', () {
    test('Markdown keeps titles, authors, links and public tags only', () {
      final Work work = _work(
        notes: 'my hidden note text',
        rating: 4,
        extraTags: const <Tag>[
          Tag(name: 'secret-shelf-tag', kind: TagKind.bookmark),
          Tag(name: 'private-label', kind: TagKind.customLabel),
          Tag(name: 'quiet-mood', kind: TagKind.mood),
          Tag(name: 'private-trope', kind: TagKind.trope),
        ],
      );
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[work],
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
      );

      expect(text, startsWith('# Cozy Fics'));
      expect(
          text,
          contains('[The Lantern Road]'
              '(https://archiveofourown.org/works/12345)'));
      expect(text, contains('by Mira Vale'));
      expect(text, contains('Tags: Harbour Lights, Mira & Toma, Slow Burn'));
      expect(text, isNot(contains('secret-shelf-tag')));
      expect(text, isNot(contains('private-label')));
      expect(text, isNot(contains('quiet-mood')));
      expect(text, isNot(contains('private-trope')));
      expect(text, isNot(contains('my hidden note text')));
      expect(text, isNot(contains('lovely prose')));
      expect(text, isNot(contains('slow middle')));
      expect(text, isNot(contains('strong plot note')));
      expect(text, isNot(contains('My rating')));
      expect(text, isNot(contains('My review')));
      expect(text, isNot(contains('My notes')));
      expect(text, isNot(contains('4/5')));
      expect(text, isNot(contains('5/5')));
      expect(text, isNot(contains('Verdict')));
    });

    test('HTML keeps the same safe fields and escapes the text', () {
      final Work work = _work(
        title: 'A <script>alert("x")</script> & More',
        author: 'A <B>',
        url: 'https://archiveofourown.org/works/12345?view=full&x=1',
        notes: '<i>my hidden note</i>',
        rating: 5,
        extraTags: const <Tag>[
          Tag(name: 'Fluff & <b>Trope</b>', kind: TagKind.freeform),
          Tag(name: 'secret-shelf-tag', kind: TagKind.bookmark),
        ],
      );
      final String text = buildShelfRecommendation(
        shelf: const Shelf(id: 1, name: 'Rainy <Day> & Co', position: 0),
        works: <Work>[work],
        format: RecommendationFormat.html,
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
      );

      expect(text, contains('<!DOCTYPE html>'));
      expect(text, contains('<h1>Rainy &lt;Day&gt; &amp; Co</h1>'));
      expect(text, contains('&lt;script&gt;'));
      expect(text, isNot(contains('<script>')));
      expect(text, contains('&quot;x&quot;'));
      expect(text, contains('A &lt;B&gt;'));
      expect(text, contains('Fluff &amp; &lt;b&gt;Trope&lt;/b&gt;'));
      expect(text, isNot(contains('<b>Trope')));
      expect(
          text,
          contains(
              'href="https://archiveofourown.org/works/12345?view=full&amp;x=1"'));
      expect(text, isNot(contains('my hidden note')));
      expect(text, isNot(contains('secret-shelf-tag')));
      expect(text, isNot(contains('lovely prose')));
      expect(text, isNot(contains('My rating')));
    });
  });

  group('optional private details', () {
    test('ratings are added only when chosen, with category stars', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[_work(rating: 4, notes: 'my hidden note text')],
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
        options: const ShelfRecommendationOptions(includeRatings: true),
      );
      expect(text, contains('My rating: 4/5'));
      expect(text, contains('Plot: 5/5'));
      expect(text, contains('World building: 4/5'));
      expect(text, isNot(contains('My review')));
      expect(text, isNot(contains('lovely prose')));
      expect(text, isNot(contains('my hidden note text')));
    });

    test('reviews are added only when chosen, without the work note', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[_work(rating: 4, notes: 'my hidden note text')],
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
        options: const ShelfRecommendationOptions(includeReviews: true),
      );
      expect(text, contains('My review'));
      expect(text, contains('Verdict: Loved it'));
      expect(text, contains('Would read again: Yes'));
      expect(text, contains('What I liked: lovely prose'));
      expect(text, contains('What did not work: slow middle'));
      expect(text, contains('Plot: strong plot note'));
      expect(text, isNot(contains('My rating')));
      expect(text, isNot(contains('Plot: 5/5')));
      expect(text, isNot(contains('my hidden note text')));
      expect(text, isNot(contains('My notes')));
    });

    test('notes are added only when chosen, without rating or review', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[_work(rating: 4, notes: 'my hidden note text')],
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
        options: const ShelfRecommendationOptions(includeNotes: true),
      );
      expect(text, contains('My notes: my hidden note text'));
      expect(text, isNot(contains('My rating')));
      expect(text, isNot(contains('My review')));
      expect(text, isNot(contains('lovely prose')));
      expect(text, isNot(contains('Verdict')));
    });

    test('HTML uses the chosen options and still escapes private text', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[_work(rating: 4, notes: '<b>my note</b>')],
        format: RecommendationFormat.html,
        reviews: <int, WorkReview>{1: _review},
        categories: _categories,
        options: const ShelfRecommendationOptions(
          includeRatings: true,
          includeReviews: true,
          includeNotes: true,
        ),
      );
      expect(text, contains('My rating: 4/5'));
      expect(text, contains('My review'));
      expect(text, contains('Verdict: Loved it'));
      expect(text, contains('My notes: &lt;b&gt;my note&lt;/b&gt;'));
      expect(text, isNot(contains('<b>my note</b>')));
    });
  });

  group('the list opens as a shelf import', () {
    final List<Work> works = <Work>[
      _work(title: 'The Lantern Road', ao3Id: '12345'),
      _work(title: 'Second Fic', ao3Id: '67890'),
    ];

    test('Markdown links are read back with their AO3 ids', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: works,
        options: const ShelfRecommendationOptions(includeNotes: true),
      );
      final ShelfList list = ShelfList.fromText(text, fileName: 'recs.md');
      expect(list.source, ShelfSource.markdown);
      expect(list.entries.map((ShelfEntry e) => e.ao3Id),
          <String>['12345', '67890']);
      expect(list.entries.map((ShelfEntry e) => e.title),
          <String>['The Lantern Road', 'Second Fic']);
    });

    test('HTML links are read back with their AO3 ids', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: works,
        format: RecommendationFormat.html,
        options: const ShelfRecommendationOptions(includeRatings: true),
      );
      final ShelfList list = ShelfList.fromText(text, fileName: 'recs.html');
      expect(list.source, ShelfSource.html);
      expect(list.entries.map((ShelfEntry e) => e.ao3Id),
          <String>['12345', '67890']);
      expect(list.entries.map((ShelfEntry e) => e.title),
          <String>['The Lantern Road', 'Second Fic']);
    });

    test('a work without a link is still listed as plain text', () {
      final String text = buildShelfRecommendation(
        shelf: _shelf,
        works: <Work>[
          const Work(
            title: 'No Link Fic',
            authors: <Author>[],
            tags: <Tag>[],
          ),
        ],
      );
      expect(text, contains('- No Link Fic by Unknown author'));
    });
  });

  group('file name', () {
    test('uses a safe slug, the date and the right extension', () {
      final DateTime day = DateTime(2026, 12, 26);
      expect(
        recommendationFileName(
            const Shelf(id: 1, name: 'Cozy & Rainy / Fics!', position: 0),
            RecommendationFormat.markdown,
            day),
        'fic-tracker-shelf-cozy-rainy-fics-2026-12-26.md',
      );
      expect(
        recommendationFileName(const Shelf(id: 1, name: '', position: 0),
            RecommendationFormat.html, day),
        'fic-tracker-shelf-shelf-2026-12-26.html',
      );
    });
  });
}
