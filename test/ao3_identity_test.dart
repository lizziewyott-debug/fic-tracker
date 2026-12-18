/// Reading the signed-in user name from the page header or address.
/// Every name here is invented.
library;

import 'package:fic_tracker/core/ao3/ao3_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the header account link gives the signed-in name', () {
    const String page = '<html><body><div id="header">'
        '<div id="greeting"><a href="/users/test_reader.7">test_reader.7</a>'
        '<a href="/users/logout">Log Out</a></div></div></body></html>';
    expect(Ao3Identity.usernameFromPage(page), 'test_reader.7');
  });

  test('a header user block works too, and percent-encoding is decoded', () {
    const String page = '<html><body><header>'
        '<div class="user"><a href="/users/fake%20reader.7/pseuds/p.2">'
        'fake reader.7</a></div></header></body></html>';
    expect(Ao3Identity.usernameFromPage(page), 'fake reader.7');
  });

  test('log-out, login and bookmark tag links are never the name', () {
    const String page = '<html><body><div id="greeting">'
        '<a href="/users/logout">Log Out</a>'
        '<a href="/users/login">Log In</a>'
        '<a href="/users/test_reader.7/bookmarks?tag_id=4">a tag</a>'
        '</div></body></html>';
    expect(Ao3Identity.usernameFromPage(page), isNull);
  });

  test('the address after sign-in gives the name', () {
    expect(
      Ao3Identity.usernameFromUrl(
        'https://archiveofourown.org/users/test_reader.7/bookmarks?page=2',
      ),
      'test_reader.7',
    );
    expect(
      Ao3Identity.usernameFromUrl(
        'https://archiveofourown.org/users/test_reader.7/pseuds/p.2/bookmarks',
      ),
      'test_reader.7',
    );
    expect(
      Ao3Identity.usernameFromUrl('https://archiveofourown.org/users/logout'),
      isNull,
    );
    expect(
      Ao3Identity.usernameFromUrl('https://example.org/users/test_reader.7'),
      isNull,
    );
  });

  test('page first, address second, null when neither has a name', () {
    const String page = '<html><body><div id="greeting">'
        '<a href="/users/test_reader.7">test_reader.7</a></div></body></html>';
    expect(Ao3Identity.username(html: page, url: 'https://archiveofourown.org'),
        'test_reader.7');
    expect(
      Ao3Identity.username(
          html: '<html><body>plain</body></html>',
          url: 'https://archiveofourown.org/users/other.2/bookmarks'),
      'other.2',
    );
    expect(Ao3Identity.username(html: '<p>plain</p>'), isNull);
  });
}
