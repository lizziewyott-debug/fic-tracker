/// Bookmark addresses for any AO3 user and pseud, with no real usernames.
library;

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:flutter_test/flutter_test.dart';

const String _sortQuery = '&bookmark_search%5Bsort_column%5D=created_at'
    '&bookmark_search%5Bsort_direction%5D=desc';

void main() {
  group('bookmark addresses', () {
    test('a plain user name makes the user bookmarks address', () {
      expect(
        Ao3Urls.bookmarkPage('test_reader.7', 3).toString(),
        'https://archiveofourown.org/users/test_reader.7/bookmarks?page=3'
        '$_sortQuery',
      );
      expect(
        Ao3Urls.homeBookmarkPage('test_reader.7').toString(),
        'https://archiveofourown.org/users/test_reader.7/bookmarks?page=1'
        '$_sortQuery',
      );
    });

    test('underscores, periods, digits, hyphens and spaces are encoded', () {
      expect(
        Ao3Urls.bookmarkPage('fake_user-7.2', 1).toString(),
        'https://archiveofourown.org/users/fake_user-7.2/bookmarks?page=1'
        '$_sortQuery',
      );
      expect(
        Ao3Urls.bookmarkPage('fake user.7', 2).toString(),
        'https://archiveofourown.org/users/fake%20user.7/bookmarks?page=2'
        '$_sortQuery',
      );
      final String unicode = Ao3Urls.bookmarkPage('fake_名前.7', 1).toString();
      expect(unicode, contains('/users/fake_%E5%90%8D%E5%89%8D.7/bookmarks'));
    });

    test('a pseud bookmark page has the pseud path', () {
      expect(
        Ao3Urls.bookmarkPage('test_reader.7', 2, pseud: 'test pseud.9')
            .toString(),
        'https://archiveofourown.org/users/test_reader.7/pseuds/'
        'test%20pseud.9/bookmarks?page=2$_sortQuery',
      );
    });

    test('a bad page number becomes page 1 and an empty user is refused', () {
      expect(
        Ao3Urls.bookmarkPage('test_reader.7', 0).queryParameters['page'],
        '1',
      );
      expect(
        () => Ao3Urls.bookmarkPage('  ', 1),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('reading bookmark addresses', () {
    test('a user bookmarks address is parsed', () {
      final Ao3BookmarkAddress? address = Ao3Urls.parseBookmarkAddress(
        'https://archiveofourown.org/users/test_reader.7/bookmarks?page=4',
      );
      expect(address, isNotNull);
      expect(address!.username, 'test_reader.7');
      expect(address.pseud, isNull);
      expect(address.page, 4);
      expect(address.isPseud, isFalse);
    });

    test('a pseud bookmarks address is parsed', () {
      final Ao3BookmarkAddress? address = Ao3Urls.parseBookmarkAddress(
        'https://archiveofourown.org/users/test_reader.7/pseuds/'
        'test%20pseud.9/bookmarks?page=2',
      );
      expect(address!.username, 'test_reader.7');
      expect(address.pseud, 'test pseud.9');
      expect(address.page, 2);
      expect(address.isPseud, isTrue);
    });

    test('encoded names are decoded and page defaults to 1', () {
      expect(
        Ao3Urls.userFromBookmarkUrl(
          'https://archiveofourown.org/users/fake%20reader.7/bookmarks',
        ),
        'fake reader.7',
      );
      expect(
        Ao3Urls.pageOf(Uri.parse(
          'https://archiveofourown.org/users/test_reader.7/bookmarks',
        )),
        1,
      );
    });

    test('a trailing slash is still the same bookmark address', () {
      expect(
        Ao3Urls.parseBookmarkAddress(
          'https://archiveofourown.org/users/test_reader.7/bookmarks/?page=2',
        )?.page,
        2,
      );
    });

    test('other AO3 pages and other sites are not bookmark addresses', () {
      expect(
          Ao3Urls.isBookmarkUrl(
              'https://archiveofourown.org/users/test_reader.7/bookmarks'),
          isTrue);
      expect(
          Ao3Urls.isBookmarkUrl(
              'https://archiveofourown.org/users/test_reader.7/works'),
          isFalse);
      expect(Ao3Urls.isBookmarkUrl('https://archiveofourown.org/works/880001'),
          isFalse);
      expect(
          Ao3Urls.isBookmarkUrl(
              'https://example.org/users/test_reader.7/bookmarks'),
          isFalse);
    });
  });
}
