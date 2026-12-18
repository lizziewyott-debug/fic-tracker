/// Saved bookmark pages: order, duplicates, non-AO3 files and AO3 stop pages.
/// Every page here is made up with invented users and works.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/saved_pages/saved_pages_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String fixture(String name) =>
    File(p.join('test', 'fixtures', 'ao3', name)).readAsStringSync();

String sample(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

String withSavedUrl(String html, String url) =>
    '<!-- saved from url=(0042)$url -->\n$html';

void main() {
  const SavedPagesImporter importer = SavedPagesImporter();

  test('pages out of order are sorted and declared', () {
    final String page1 = withSavedUrl(
      fixture('bookmarks_skin_default.html'),
      'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1',
    );
    const String page2 = '<html><body><div class="bookmarks-index">'
        '<h3 class="heading">2 - 2 of 2 Bookmarks</h3>'
        '<ol class="bookmark index group">'
        '<li id="bookmark_880003" class="bookmark blurb group">'
        '<div class="header module"><h4 class="heading">'
        '<a href="/works/880003">Last Made-up Work</a></h4></div>'
        '<div class="user module group"><ul class="tags">'
        '<li><a href="/users/test_reader.7/bookmarks?tag_id=3">third</a>'
        '</li></ul></div></li></ol></div></body></html>';
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      const SavedPageInput(name: 'bookmarks page 2.html', html: page2),
      SavedPageInput(name: 'bookmarks page 1.html', html: page1),
    ]);

    expect(plan.outOfOrder, isTrue);
    expect(
        plan.accepted.map((SavedPagePreview p) => p.pageNumber), <int>[1, 2]);
    expect(plan.accepted.map((SavedPagePreview p) => p.bookmarkCount),
        <int>[2, 1]);
    expect(plan.missingPages, isEmpty);
    expect(plan.totalBookmarksToImport, 3);
    expect(plan.totalWithTags, 2);
    expect(plan.totalBookmarks, 2);
    expect(plan.previews.first.pageNumber, 2);
    expect(plan.previews.first.status, SavedPageStatus.bookmarks);
  });

  test('the same page twice is skipped as a duplicate', () {
    final String html = withSavedUrl(
      fixture('bookmarks_skin_default.html'),
      'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1',
    );
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      SavedPageInput(name: 'bookmarks.html', html: html),
      SavedPageInput(name: 'bookmarks copy.html', html: html),
    ]);

    expect(plan.accepted, hasLength(1));
    expect(plan.duplicates, 1);
    expect(plan.previews.last.status, SavedPageStatus.duplicate);
    expect(plan.previews.last.accepted, isFalse);
    expect(plan.previews.last.message, contains('same page'));
  });

  test('a non-AO3 file is rejected with a clear reason', () {
    const String other = '<!DOCTYPE html><html><head><title>My notes</title>'
        '</head><body><h1>Shopping list</h1><p>Milk and tea.</p></body></html>';
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      const SavedPageInput(name: 'notes.html', html: other),
    ]);

    expect(plan.accepted, isEmpty);
    expect(plan.previews.single.status, SavedPageStatus.notAo3);
    expect(plan.previews.single.accepted, isFalse);
    expect(plan.previews.single.message, contains('not an AO3 page'));
  });

  test('a saved file from another site is rejected even if it links to AO3',
      () {
    const String other = '<html><body><a href="https://archiveofourown.org/'
        'users/test_reader.7/bookmarks">AO3</a></body></html>';
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      const SavedPageInput(
        name: 'bookmarks.html',
        html: other,
        sourceUrl: 'https://example.org/copied.html',
      ),
    ]);
    expect(plan.accepted, isEmpty);
    expect(plan.previews.single.status, SavedPageStatus.notAo3);
  });

  test('challenge, block, rate-limit and sign-in pages are not imported', () {
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      SavedPageInput(
        name: 'challenge.html',
        html: sample('challenge.html'),
      ),
      SavedPageInput(
        name: 'blocked.html',
        html: sample('blocked.html'),
      ),
      SavedPageInput(
        name: 'rate_limited.html',
        html: sample('rate_limited.html'),
      ),
      SavedPageInput(
        name: 'sign_in.html',
        html: sample('sign_in.html'),
      ),
    ]);

    expect(plan.accepted, isEmpty);
    expect(
        plan.previews.map((SavedPagePreview p) => p.status), <SavedPageStatus>[
      SavedPageStatus.challenge,
      SavedPageStatus.blocked,
      SavedPageStatus.rateLimited,
      SavedPageStatus.signIn,
    ]);
    expect(plan.previews.every((SavedPagePreview p) => !p.accepted), isTrue);
    expect(plan.previews.every((SavedPagePreview p) => p.message.isNotEmpty),
        isTrue);
  });

  test('a broken empty page with a count is rejected, not imported as empty',
      () {
    final String broken = withSavedUrl(
      fixture('bookmarks_empty_with_count.html'),
      'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1',
    );
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      SavedPageInput(name: 'bookmarks page 1.html', html: broken),
    ]);

    expect(plan.accepted, isEmpty);
    expect(plan.previews.single.status, SavedPageStatus.error);
    expect(plan.previews.single.message, contains('no bookmark entries'));
  });

  test('a confirmed empty list is accepted with zero bookmarks', () {
    const String empty = '<html><body><div class="bookmarks-index">'
        '<h2>My Bookmarks</h2><h3 class="heading">0 Bookmarks</h3>'
        '<ol class="bookmark index group"></ol></div></body></html>';
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      const SavedPageInput(name: 'bookmarks.html', html: empty),
    ]);

    expect(plan.accepted, hasLength(1));
    expect(plan.accepted.single.status, SavedPageStatus.emptyList);
    expect(plan.accepted.single.bookmarkCount, 0);
    expect(plan.totalBookmarksToImport, 0);
  });

  test('pages come from the same parser as automatic import', () {
    final String html = fixture('bookmarks_skin_custom.html');
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      SavedPageInput(
        name: 'bookmarks page 1.html',
        html: withSavedUrl(
          html,
          'https://archiveofourown.org/users/test_reader.7/pseuds/'
          'test%20pseud.9/bookmarks?page=1',
        ),
      ),
    ]);
    expect(plan.accepted, hasLength(1));
    final SavedPagePreview preview = plan.accepted.single;
    expect(preview.username, 'test_reader.7');
    expect(preview.pseud, 'test pseud.9');
    expect(preview.pageNumber, 1);
    expect(preview.totalPages, 2);
    expect(preview.totalBookmarks, 2);
    expect(preview.parsed!.bookmarks.first.bookmarkTags,
        <String>['rainy day', 'favorite']);
  });

  test('bytes from a file picker are decoded and read', () {
    final String html = fixture('bookmarks_skin_default.html');
    final SavedPageInput input = SavedPageInput.fromBytes(
      name: 'bookmarks page 1.html',
      bytes: <int>[0xEF, 0xBB, 0xBF, ...utf8.encode(html)],
    );
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[input]);
    expect(plan.accepted, hasLength(1));
    expect(plan.accepted.single.pageNumber, 1);
    expect(plan.accepted.single.bookmarkCount, 2);
  });

  test('a gap in page numbers is reported', () {
    final SavedPagesPlan plan = importer.inspect(<SavedPageInput>[
      SavedPageInput(
        name: 'bookmarks page 1.html',
        html: fixture('bookmarks_skin_default.html'),
      ),
      const SavedPageInput(
        name: 'bookmarks page 3.html',
        html: '<html><body><div class="bookmarks-index">'
            '<h3 class="heading">5 - 5 of 5 Bookmarks</h3>'
            '<ol class="bookmark index group">'
            '<li id="bookmark_5" class="bookmark blurb group">'
            '<div class="header module"><h4 class="heading">'
            '<a href="/works/5">Page Three Work</a></h4></div></li>'
            '</ol></div></body></html>',
      ),
    ]);
    expect(
        plan.accepted.map((SavedPagePreview p) => p.pageNumber), <int>[1, 3]);
    expect(plan.missingPages, <int>[2]);
  });
}
