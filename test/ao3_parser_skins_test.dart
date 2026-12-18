/// Bookmark parsing across AO3 skins, hidden sections, special pages and
/// confirmed empty lists. Every user, work and tag here is invented.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/parse/ao3_parser.dart';
import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const Ao3Parser parser = Ao3Parser();

String fixture(String name) =>
    File(p.join('test', 'fixtures', 'ao3', name)).readAsStringSync();

String sample(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

Map<String, Object?> summary(ParsedBookmarkPage page) {
  final ParsedBookmark first = page.bookmarks.first;
  final ParsedBookmark second = page.bookmarks.last;
  return <String, Object?>{
    'titles': page.bookmarks.map((ParsedBookmark b) => b.title).toList(),
    'ids': page.bookmarks.map((ParsedBookmark b) => b.ao3Id).toList(),
    'authors': page.bookmarks
        .map((ParsedBookmark b) => b.authors.map((a) => a.name).toList())
        .toList(),
    'work tags':
        first.tags.map((ParsedTag t) => '${t.kind.name}:${t.name}').toList(),
    'bookmark tags': first.bookmarkTags,
    'notes': first.bookmarkNotes,
    'bookmark date': first.bookmarkedAt,
    'work date': first.lastUpdated,
    'private': first.isPrivate,
    'rec': first.isRec,
    'collections': first.bookmarkCollections,
    'series': '${first.seriesName}/${first.seriesId}/${first.seriesPosition}',
    'words': first.wordCount,
    'chapters': '${first.chaptersPosted}/${first.chaptersTotal}',
    'second tags':
        second.tags.map((ParsedTag t) => '${t.kind.name}:${t.name}').toList(),
    'second bookmark tags': second.bookmarkTags,
    'total pages': page.totalPages,
    'total bookmarks': page.totalBookmarks,
  };
}

void main() {
  group('AO3 skins give the same bookmarks', () {
    final Map<String, Map<String, Object?>> results =
        <String, Map<String, Object?>>{
      'default': summary(
          parser.parseBookmarkPage(fixture('bookmarks_skin_default.html'))),
      'reversi-like': summary(
          parser.parseBookmarkPage(fixture('bookmarks_skin_reversi.html'))),
      'custom site and work skin': summary(
          parser.parseBookmarkPage(fixture('bookmarks_skin_custom.html'))),
    };

    test('all skins have the expected values', () {
      final Map<String, Object?> first = results['default']!;
      expect(
          first['titles'], <String>['The Clockwork Garden', 'A Quiet Signal']);
      expect(first['ids'], <String>['880001', '880002']);
      expect(first['authors'], <List<String>>[
        <String>['fake_writer.9'],
        <String>['other_writer'],
      ]);
      expect(first['work tags'], <String>[
        'fandom:Original Work',
        'warning:No Archive Warnings Apply',
        'freeform:Fluff',
      ]);
      expect(first['bookmark tags'], <String>['rainy day', 'favorite']);
      expect(first['notes'], 'Line one.\nLine two.');
      expect(first['bookmark date'], DateTime(2026, 4, 2));
      expect(first['work date'], DateTime(2026, 4, 1));
      expect(first['private'], isTrue);
      expect(first['rec'], isTrue);
      expect(first['collections'], 'Quiet Corner');
      expect(first['series'], 'Clockwork Tales/99/1');
      expect(first['words'], 1200);
      expect(first['chapters'], '2/4');
      expect(first['second tags'],
          <String>['fandom:Mystery', 'character:Detective']);
      expect(first['second bookmark tags'], isEmpty);
      expect(first['total pages'], 2);
      expect(first['total bookmarks'], 2);
    });

    test('every skin gives exactly the same result', () {
      expect(results['reversi-like'], results['default']);
      expect(results['custom site and work skin'], results['default']);
    });

    test('hidden tags and notes are still read from the DOM', () {
      final ParsedBookmarkPage reversi =
          parser.parseBookmarkPage(fixture('bookmarks_skin_reversi.html'));
      final ParsedBookmark bookmark = reversi.bookmarks.first;
      expect(bookmark.tags.any((ParsedTag t) => t.name == 'Fluff'), isTrue);
      expect(bookmark.bookmarkTags, contains('rainy day'));
      expect(bookmark.bookmarkNotes, contains('Line two.'));
    });
  });

  group('restricted, deleted, adult and empty pages', () {
    const String page = '<html><body><div class="bookmarks-index">'
        '<h2>My Bookmarks</h2><h3>1 - 3 of 3 Bookmarks</h3>'
        '<ol class="bookmark index group">'
        '<li id="bookmark_1" class="bookmark blurb group restricted">'
        '<div class="header module"><h4 class="heading">'
        '<a href="/works/1">A Restricted Work</a></h4>'
        '<p class="message">This work is only available to registered users '
        'of the Archive.</p></div>'
        '<div class="user module group"><ul class="tags">'
        '<li><a href="/users/test_reader.7/bookmarks?tag_id=7">locked pick</a>'
        '</li></ul></div></li>'
        '<li id="bookmark_2" class="bookmark blurb group deleted">'
        '<div class="header module"><h4 class="heading">'
        '<span>Deleted Work</span></h4>'
        '<p class="message">This work has been deleted.</p></div></li>'
        '<li id="bookmark_3" class="bookmark blurb group">'
        '<div class="header module"><h4 class="heading">'
        '<a href="/works/3">A Hidden Warning Work</a></h4>'
        '<ul class="tags commas" style="display:none">'
        '<li class="warnings"><a href="/tags/Graphic%20Depictions">'
        'Graphic Depictions</a></li></ul></div></li>'
        '</ol></div></body></html>';

    test('restricted and deleted bookmarks stay in the list', () {
      final ParsedBookmarkPage result = parser.parseBookmarkPage(page);
      expect(result.bookmarks, hasLength(3));
      expect(result.unexpectedEmpty, isFalse);
      final ParsedBookmark restricted = result.bookmarks[0];
      expect(restricted.title, 'A Restricted Work');
      expect(restricted.isRestricted, isTrue);
      expect(restricted.bookmarkTags, <String>['locked pick']);
      final ParsedBookmark deleted = result.bookmarks[1];
      expect(deleted.isDeleted, isTrue);
      expect(deleted.title, 'Deleted Work');
      final ParsedBookmark hidden = result.bookmarks[2];
      expect(
        hidden.tags
            .where((ParsedTag t) => t.kind == TagKind.warning)
            .map((t) => t.name),
        <String>['Graphic Depictions'],
      );
    });

    test('an adult-content notice is flagged, not taken for an empty list', () {
      final ParsedBookmarkPage result = parser.parseBookmarkPage(
        '<html><body><h2 class="landmark heading">This work could have adult '
        'content. If you proceed, you have agreed that you are willing to see '
        'such content.</h2><p><a href="/works/1?view_adult=true">Proceed</a>'
        '</p></body></html>',
      );
      expect(result.isAdultNotice, isTrue);
      expect(result.isSpecialPage, isTrue);
      expect(result.unexpectedEmpty, isFalse);
      expect(result.bookmarks, isEmpty);
    });

    test('challenge, block, rate-limit and sign-in pages are flagged', () {
      expect(parser.parseBookmarkPage(sample('challenge.html')).isChallenge,
          isTrue);
      expect(
          parser.parseBookmarkPage(sample('blocked.html')).isBlocked, isTrue);
      expect(
          parser.parseBookmarkPage(sample('rate_limited.html')).isRateLimited,
          isTrue);
      expect(
          parser.parseBookmarkPage(sample('sign_in.html')).needsSignIn, isTrue);
      expect(parser.parseBookmarkPage(sample('sign_in.html')).unexpectedEmpty,
          isFalse);
    });

    test('a real empty list has a zero count and is not unexpected', () {
      final ParsedBookmarkPage zero = parser.parseBookmarkPage(
        '<html><body><div class="bookmarks-index"><h2>My Bookmarks</h2>'
        '<h3 class="heading">0 Bookmarks</h3>'
        '<ol class="bookmark index group"></ol></div></body></html>',
      );
      expect(zero.bookmarks, isEmpty);
      expect(zero.isEmptyConfirmed, isTrue);
      expect(zero.unexpectedEmpty, isFalse);

      final ParsedBookmarkPage emptyList = parser.parseBookmarkPage(
        '<html><body><div class="bookmarks-index"><h2>My Bookmarks</h2>'
        '<ol class="bookmark index group"></ol></div></body></html>',
      );
      expect(emptyList.isEmptyConfirmed, isTrue);
      expect(emptyList.unexpectedEmpty, isFalse);
    });
  });
}
