/// Finds the signed-in AO3 user name from the page or its address.
///
/// AO3 shows the user's own name in the header account link after sign-in:
/// `<a href="/users/<name>">name</a>` inside `#greeting` or the header user
/// block. The address after sign-in is `/users/<name>` (or a subpage). A name
/// typed into a setting is never trusted as the source of the bookmarks
/// address: the signed-in page is the source.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'ao3_urls.dart';

class Ao3Identity {
  const Ao3Identity._();

  /// AO3 paths under /users/ that are not account names.
  static const Set<String> reserved = <String>{
    'login',
    'logout',
    'signup',
    'password',
    'index',
    'new',
    'edit',
  };

  /// Reads the signed-in name from the header account link.
  ///
  /// It looks at the structure only: the greeting/header account link and its
  /// `/users/...` address. A log-out link, a bookmark tag link or a note is
  /// never taken for the account name.
  static String? usernameFromPage(String html) {
    if (html.trim().isEmpty) {
      return null;
    }
    final Document doc = html_parser.parse(html);
    final List<Element> candidates = <Element>[
      ...doc.querySelectorAll('#greeting a[href*="/users/"]'),
      ...doc.querySelectorAll('#header .user a[href*="/users/"]'),
      ...doc.querySelectorAll('header .user a[href*="/users/"]'),
      ...doc.querySelectorAll('.header .user a[href*="/users/"]'),
      ...doc.querySelectorAll('.user a[href^="/users/"]'),
    ];
    for (final Element link in candidates) {
      final String href = (link.attributes['href'] ?? '').trim();
      if (href.isEmpty || href.contains('?')) {
        continue;
      }
      final String? fromHref = _nameFromHref(href);
      if (fromHref != null) {
        return fromHref;
      }
    }
    return null;
  }

  /// Reads the signed-in name from an AO3 address.
  ///
  /// `/users/<name>`, `/users/<name>/bookmarks`, `/users/<name>/pseuds/...`
  /// all give `<name>`. Login, logout and other account paths give null.
  static String? usernameFromUrl(String url) {
    final String? fromBookmark = Ao3Urls.userFromBookmarkUrl(url);
    if (fromBookmark != null) {
      return fromBookmark;
    }
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || !Ao3Urls.isAo3Url(url)) {
      return null;
    }
    final List<String> segments =
        uri.pathSegments.where((String part) => part.isNotEmpty).toList();
    if (segments.length < 2 || segments[0].toLowerCase() != 'users') {
      return null;
    }
    final String name = segments[1].trim();
    if (!_validName(name)) {
      return null;
    }
    return name;
  }

  /// Reads the name from a page first, then from the address.
  static String? username({String? html, String? url}) {
    if (html != null) {
      final String? fromPage = usernameFromPage(html);
      if (fromPage != null) {
        return fromPage;
      }
    }
    if (url != null) {
      return usernameFromUrl(url);
    }
    return null;
  }

  static String? _nameFromHref(String href) {
    final Uri? uri = Uri.tryParse(href);
    if (uri == null) {
      return null;
    }
    final List<String> segments =
        uri.pathSegments.where((String part) => part.isNotEmpty).toList();
    if (segments.length < 2 || segments[0].toLowerCase() != 'users') {
      return null;
    }
    final String name = segments[1].trim();
    return _validName(name) ? name : null;
  }

  static bool _validName(String name) {
    if (name.isEmpty || reserved.contains(name.toLowerCase())) {
      return false;
    }
    // AO3 names can have letters, digits, underscores, periods, hyphens and
    // other Unicode letters. They cannot have slash or whitespace-only text.
    return !name.contains('/') && name.trim().isNotEmpty;
  }
}
