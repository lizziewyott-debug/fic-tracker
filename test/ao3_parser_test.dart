/// Stage 2: the AO3 page parsers, tested against made-up sample pages.
///
/// No test here touches the network. The files in test/fixtures/ao3/ are
/// invented pages that copy AO3's markup, so parsing can be checked again and
/// again without asking AO3 anything.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/parse/ao3_parser.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:flutter_test/flutter_test.dart';

const Ao3Parser parser = Ao3Parser();

String sample(String name) =>
    File('test/fixtures/ao3/$name').readAsStringSync();

void main() {
  test('an adult-content warning is not a work that AO3 removed', () {
    const String warning = '<html><body>'
        '<h2 class="landmark heading">This work could have adult content. '
        'If you proceed, you have agreed that you are willing to see such '
        'content.</h2>'
        '<p><a href="/works/123?view_adult=true">Proceed</a></p>'
        '</body></html>';

    // A doubt is not proof. The sync must skip this page, not flag the work.
    expect(
      () => parser.parseWorkPage(warning),
      throwsA(isA<Ao3ParseException>()),
    );
  });

  group('AO3 addresses', () {
    test('bookmark, history and work addresses are built', () {
      expect(
        Ao3Urls.bookmarkPage('tester', 3).toString(),
        'https://archiveofourown.org/users/tester/bookmarks?page=3'
        '&bookmark_search%5Bsort_column%5D=created_at'
        '&bookmark_search%5Bsort_direction%5D=desc',
      );
      expect(
        Ao3Urls.historyPage('tester', 2).toString(),
        'https://archiveofourown.org/users/tester/readings?page=2',
      );
      expect(
        Ao3Urls.workPage('1234567').toString(),
        'https://archiveofourown.org/works/1234567?view_adult=true',
      );
    });

    test('ids are read from links and relative links are made full', () {
      expect(Ao3Urls.workIdFromUrl('/works/1234567'), '1234567');
      expect(
          Ao3Urls.workIdFromUrl(
              'https://archiveofourown.org/works/999?view_adult=true'),
          '999');
      expect(Ao3Urls.workIdFromUrl('https://example.org/stories/42'), isNull);
      expect(Ao3Urls.seriesIdFromUrl('/series/555'), '555');
      expect(
          Ao3Urls.absolute('/works/1'), 'https://archiveofourown.org/works/1');
      expect(Ao3Urls.isAo3Url('https://archiveofourown.org/works/1'), isTrue);
      expect(Ao3Urls.isAo3Url('https://example.org/works/1'), isFalse);
    });
  });

  group('bookmark list', () {
    test('a full bookmark keeps every field', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(sample('bookmarks_page1.html'));
      final ParsedBookmark first = page.bookmarks.first;

      expect(first.ao3Id, '1234567');
      expect(first.title, 'A Study in Sea Glass');
      expect(first.workUrl, 'https://archiveofourown.org/works/1234567');
      expect(first.authors.single.name, 'tidewatcher');
      expect(first.authors.single.ao3Url, contains('/users/tidewatcher'));
      expect(first.wordCount, 12345);
      expect(first.chaptersPosted, 3);
      expect(first.chaptersTotal, 10);
      expect(first.workStatusText, 'Work in Progress');
      expect(first.summary, contains('lighthouse'));
      expect(first.lastUpdated, DateTime(2026, 3, 4));
      expect(first.bookmarkTags, <String>['comfort read', 'winter']);
      expect(first.bookmarkNotes, 'Reread every winter.');
      expect(first.bookmarkCollections, 'Cozy Corner');
      expect(first.bookmarkId, '900001');
      expect(first.isExternal, isFalse);
      expect(first.isPrivate, isFalse);
    });

    test('work tags keep their groups', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(sample('bookmarks_page1.html'));
      final List<ParsedTag> tags = page.bookmarks.first.tags;

      List<String> names(TagKind kind) => tags
          .where((ParsedTag tag) => tag.kind == kind)
          .map((ParsedTag tag) => tag.name)
          .toList();

      expect(names(TagKind.fandom), <String>['Original Work', 'Merpeople']);
      expect(names(TagKind.relationship), <String>['A/B']);
      expect(names(TagKind.character), <String>['A']);
      expect(names(TagKind.warning), <String>['No Archive Warnings Apply']);
      expect(names(TagKind.freeform), <String>['Fluff', 'Found Family']);
    });

    test('the series line is read from a bookmark', () {
      final ParsedBookmark first = parser
          .parseBookmarkPage(sample('bookmarks_page1.html'))
          .bookmarks
          .first;
      expect(first.seriesName, 'Salt and Light');
      expect(first.seriesId, '555');
      expect(first.seriesPosition, 2);
    });

    test('a restricted bookmark keeps the title and the note that it is locked',
        () {
      final ParsedBookmark second =
          parser.parseBookmarkPage(sample('bookmarks_page1.html')).bookmarks[1];
      expect(second.title, 'Under Lock and Key');
      expect(second.isRestricted, isTrue);
      expect(second.isPrivate, isTrue);
      expect(second.summary, isNull);
      expect(second.bookmarkTags, <String>['private pick']);
    });

    test('an external bookmark has no AO3 id and keeps its outside link', () {
      final ParsedBookmark third =
          parser.parseBookmarkPage(sample('bookmarks_page1.html')).bookmarks[2];
      expect(third.ao3Id, isNull);
      expect(third.isExternal, isTrue);
      expect(third.workUrl, 'https://example.org/stories/42');
      expect(third.isRec, isTrue);
      expect(third.bookmarkNotes, 'Saved from an old site.');
    });

    test('the number of pages comes from the pager', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(sample('bookmarks_page1.html'));
      expect(page.totalPages, 4);
      expect(page.page, 1);
      expect(page.bookmarks, hasLength(3));
    });

    test('the last page has no Next link but still knows its number', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(sample('bookmarks_page4.html'), page: 4);
      expect(page.totalPages, 4);
      expect(page.bookmarks.single.workStatusText, 'Complete Work');
      expect(page.bookmarks.single.chaptersPosted, 1);
    });

    test('a log-in page says a sign-in is needed instead of failing', () {
      final ParsedBookmarkPage page =
          parser.parseBookmarkPage(sample('login.html'));
      expect(page.needsSignIn, isTrue);
      expect(page.bookmarks, isEmpty);
      expect(parser.needsSignIn(sample('login.html')), isTrue);
    });
  });

  group('work page', () {
    test('every tag group, the rating and the series are read', () {
      final ParsedWorkDetails work =
          parser.parseWorkPage(sample('work_page.html'));

      expect(work.title, 'A Study in Sea Glass');
      expect(work.authors.single.name, 'tidewatcher');
      expect(work.rating, 'Teen And Up Audiences');
      expect(work.warnings.single.name, 'No Archive Warnings Apply');
      expect(work.fandoms.map((ParsedTag t) => t.name),
          <String>['Original Work', 'Merpeople']);
      expect(work.relationships.single.name, 'A/B');
      expect(work.characters.single.name, 'A');
      expect(work.freeformTags.map((ParsedTag t) => t.name),
          <String>['Fluff', 'Found Family']);
      expect(work.language, 'English');
      expect(work.wordCount, 12345);
      expect(work.chaptersPosted, 3);
      expect(work.chaptersTotal, 10);
      expect(work.isComplete, isFalse);
      expect(work.lastUpdated, DateTime(2026, 3, 4));
      expect(work.seriesName, 'Salt and Light');
      expect(work.seriesId, '555');
      expect(work.seriesPosition, 2);
      expect(work.allTags, hasLength(7));
      expect(work.isDeleted, isFalse);
    });

    test('the work page shows AO3\'s own numbers', () {
      final ParsedWorkDetails work =
          parser.parseWorkPage(sample('work_page.html'));

      expect(work.kudos, 321);
      expect(work.hits, 98765);
      expect(work.bookmarks, 1204);
      expect(work.comments, 42);
      expect(work.collections, 3);
    });

    test('a work page with no numbers gives none, not zero', () {
      final ParsedWorkDetails work = parser.parseWorkPage(
        '<html><body><div class="work"><h2 class="title">Bare</h2>'
        '</div></body></html>',
      );

      expect(work.kudos, isNull);
      expect(work.hits, isNull);
      expect(work.comments, isNull);
    });

    test('a missing work is marked deleted and does not throw', () {
      final ParsedWorkDetails work =
          parser.parseWorkPage(sample('work_not_found.html'));
      expect(work.isDeleted, isTrue);
      expect(work.isEmpty, isTrue);
    });
  });

  group('history', () {
    test('each history entry keeps its work and last visit', () {
      final ParsedHistoryPage page =
          parser.parseHistoryPage(sample('history_page1.html'));
      expect(page.entries, hasLength(2));
      expect(page.totalPages, 2);
      expect(page.entries.first.ao3Id, '1234567');
      expect(page.entries.first.title, 'A Study in Sea Glass');
      expect(page.entries.first.visitedAt, DateTime(2026, 3, 4));
      expect(page.entries.first.chapter, 3);
      expect(page.entries[1].chapter, isNull);
    });

    test('a page that says history is off is reported as off', () {
      final ParsedHistoryPage page =
          parser.parseHistoryPage(sample('history_off.html'));
      expect(page.historyIsOff, isTrue);
      expect(page.entries, isEmpty);
    });
  });

  test('a page that is not a bookmark list throws a clear error', () {
    expect(
      () => parser.parseBookmarkPage(
          '<html><body><h2>Something else</h2></body></html>'),
      throwsA(isA<Ao3ParseException>()),
    );
  });
}
