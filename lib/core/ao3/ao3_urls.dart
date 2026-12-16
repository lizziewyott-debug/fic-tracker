/// AO3 addresses, built and read in one place.
///
/// AO3 has no API, so the app uses the same web addresses a browser uses. These
/// helpers keep the address shapes in one file instead of in every screen.
library;

class Ao3Urls {
  const Ao3Urls._();

  static const String site = 'https://archiveofourown.org';

  /// My bookmarks, one page at a time.
  ///
  /// AO3 looks up the user name in the address. "me" is not a user name, so AO3
  /// shows its "page not found" page. Always pass the real AO3 sign-in name.
  static Uri bookmarkPage(String username, int page) =>
      Uri.parse('$site/users/${_user(username)}/bookmarks?page=$page');

  /// My reading history, one page at a time. Needs my real AO3 name too.
  static Uri historyPage(String username, int page) =>
      Uri.parse('$site/users/${_user(username)}/readings?page=$page');

  static String _user(String username) {
    final String clean = username.trim();
    if (clean.isEmpty) {
      throw ArgumentError('The AO3 user name is needed for this address.');
    }
    return Uri.encodeComponent(clean);
  }

  /// A work's own page.
  ///
  /// `view_adult=true` asks AO3 to show the work instead of its adult-content
  /// warning. Without it, a warning page looks like a missing work.
  static Uri workPage(String ao3Id) =>
      Uri.parse('$site/works/$ao3Id?view_adult=true');

  /// An author's works, used to look for new works by an author I follow.
  static Uri authorWorksPage(String authorName, {int page = 1}) {
    final String name = Uri.encodeComponent(authorName.trim());
    return Uri.parse('$site/users/$name/works?page=$page');
  }

  /// An author's catalog, one page at a time. The same address the author's
  /// works page uses.
  static Uri authorCatalogPage(String authorName, {int page = 1}) =>
      authorWorksPage(authorName, page: page);

  /// A tag's own page, where AO3 shows its main tag and its synonyms.
  static Uri tagPage(String tagName) {
    final String name = Uri.encodeComponent(tagName.trim());
    return Uri.parse('$site/tags/$name');
  }

  static final RegExp _workPattern = RegExp(r'/works/(\d+)');
  static final RegExp _seriesPattern = RegExp(r'/series/(\d+)');

  /// The work id in a link, for example "1234567". Null for other links.
  static String? workIdFromUrl(String url) {
    final RegExpMatch? match = _workPattern.firstMatch(url);
    return match?.group(1);
  }

  static String? seriesIdFromUrl(String url) {
    final RegExpMatch? match = _seriesPattern.firstMatch(url);
    return match?.group(1);
  }

  /// The author name in an author link (`/users/name`), or null.
  static final RegExp _userPattern = RegExp(r'/users/([^/?#]+)');

  static String? authorNameFromUrl(String url) {
    final RegExpMatch? match = _userPattern.firstMatch(url);
    if (match == null) {
      return null;
    }
    return Uri.decodeComponent(match.group(1) ?? '');
  }

  static bool isAo3Url(String url) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme) {
      return false;
    }
    final String host = uri.host.toLowerCase();
    return host == 'archiveofourown.org' ||
        host.endsWith('.archiveofourown.org');
  }

  /// Turns a link from a page ("/works/123") into a full address.
  static String absolute(String href) {
    final String link = href.trim();
    if (link.isEmpty) {
      return site;
    }
    return Uri.parse(site).resolve(link).toString();
  }
}
