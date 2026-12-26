/// AO3 addresses, built and read in one place.
///
/// AO3 has no API, so the app uses the same web addresses a browser uses. These
/// helpers keep the address shapes in one file instead of in every screen.
library;

import '../sync/page_import_position.dart';

class Ao3Urls {
  const Ao3Urls._();

  static const String site = 'https://archiveofourown.org';

  /// Bookmarks for any AO3 user, one page at a time.
  ///
  /// AO3 looks up the user name in the address. "me" is not a user name, so AO3
  /// shows its "page not found" page. Always pass the real AO3 name.
  ///
  /// A pseud bookmark list uses `/users/<user>/pseuds/<pseud>/bookmarks`.
  /// Every part is percent-encoded, so underscores, periods, digits, spaces and
  /// non-ASCII names all make a valid address.
  static Uri bookmarkPage(String username, int page, {String? pseud}) {
    final String user = _user(username);
    final String cleanPseud = pseud?.trim() ?? '';
    final int safePage = page < 1 ? 1 : page;
    final String path = cleanPseud.isEmpty
        ? '/users/$user/bookmarks'
        : '/users/$user/pseuds/${_user(cleanPseud)}/bookmarks';
    // One fixed sort order for every import: newest bookmark first. Without
    // an explicit order AO3 may reorder pages between runs.
    return Uri.parse('$site$path').replace(queryParameters: <String, String>{
      'page': '$safePage',
      'bookmark_search[sort_column]': kImportSortColumn,
      'bookmark_search[sort_direction]': kImportSortDirection,
    });
  }

  /// The first page of a user's bookmarks (or a pseud's bookmarks).
  static Uri homeBookmarkPage(String username, {String? pseud}) =>
      bookmarkPage(username, 1, pseud: pseud);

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

  /// A user or pseud bookmark address, broken into its parts.
  static Ao3BookmarkAddress? parseBookmarkAddress(String url) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || !isAo3Url(url)) {
      return null;
    }
    final List<String> segments =
        uri.pathSegments.where((String part) => part.isNotEmpty).toList();
    // /users/<user>/bookmarks
    // /users/<user>/pseuds/<pseud>/bookmarks
    String username;
    String? pseud;
    if (segments.length == 3 &&
        segments[0].toLowerCase() == 'users' &&
        segments[2].toLowerCase() == 'bookmarks') {
      username = segments[1];
    } else if (segments.length == 5 &&
        segments[0].toLowerCase() == 'users' &&
        segments[2].toLowerCase() == 'pseuds' &&
        segments[4].toLowerCase() == 'bookmarks') {
      username = segments[1];
      pseud = segments[3];
    } else {
      return null;
    }
    if (username.trim().isEmpty) {
      return null;
    }
    if (pseud != null && pseud.trim().isEmpty) {
      pseud = null;
    }
    return Ao3BookmarkAddress(
      username: username.trim(),
      pseud: pseud?.trim(),
      page: pageOf(uri),
    );
  }

  /// True for an AO3 user or pseud bookmarks address.
  static bool isBookmarkUrl(String url) => parseBookmarkAddress(url) != null;

  /// The user name in a user or pseud bookmarks address, or null.
  static String? userFromBookmarkUrl(String url) =>
      parseBookmarkAddress(url)?.username;

  /// The page number in a bookmark address. A missing or bad value means 1.
  static int pageOf(Uri uri) {
    final int? page = int.tryParse(uri.queryParameters['page'] ?? '');
    return page == null || page < 1 ? 1 : page;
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

/// The parts of an AO3 user or pseud bookmarks address.
class Ao3BookmarkAddress {
  const Ao3BookmarkAddress({
    required this.username,
    this.pseud,
    required this.page,
  });

  final String username;
  final String? pseud;
  final int page;

  bool get isPseud => pseud != null && pseud!.isNotEmpty;

  @override
  String toString() =>
      'Ao3BookmarkAddress($username, pseud: $pseud, page: $page)';
}
