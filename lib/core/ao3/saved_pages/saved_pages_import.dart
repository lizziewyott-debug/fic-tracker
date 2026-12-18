/// Imports bookmark pages saved from a regular browser ("Webpage, HTML only").
///
/// The files stay on the device. This reader uses the same [Ao3Parser] as the
/// automatic import, so a saved page and a live page give the same bookmarks,
/// bookmark tags and notes. It checks page order, duplicates, non-AO3 files
/// and AO3 check/error pages before anything is imported.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../ao3_identity.dart';
import '../ao3_urls.dart';
import '../fetch/ao3_answer.dart';
import '../parse/ao3_parser.dart';
import '../parse/parsed.dart';

/// What a saved file is.
enum SavedPageStatus {
  bookmarks,
  emptyList,
  challenge,
  rateLimited,
  blocked,
  signIn,
  notFound,
  adultNotice,
  error,
  notAo3,
  notBookmarksPage,
  duplicate,
}

/// One saved HTML file, given as text or bytes from a file picker.
class SavedPageInput {
  const SavedPageInput({
    required this.name,
    required this.html,
    this.sourceUrl,
    this.pageHint,
  });

  /// Decodes a picked file. A file with broken bytes is not rejected here;
  /// its text is decoded with replacement characters.
  factory SavedPageInput.fromBytes({
    required String name,
    required List<int> bytes,
    String? sourceUrl,
    int? pageHint,
  }) {
    String html = utf8.decode(bytes, allowMalformed: true);
    if (html.startsWith('\uFEFF')) {
      html = html.substring(1);
    }
    return SavedPageInput(
      name: name,
      html: html,
      sourceUrl: sourceUrl,
      pageHint: pageHint,
    );
  }

  /// Reads one file from disk. On Android the UI can use [fromBytes] instead
  /// when the file picker gives bytes.
  static Future<SavedPageInput> fromFile(String path) async {
    final File file = File(path);
    final List<int> bytes = await file.readAsBytes();
    return SavedPageInput.fromBytes(
      name: path.replaceAll('\\', '/').split('/').last,
      bytes: bytes,
    );
  }

  /// File name, used to find the page number and show the preview.
  final String name;
  final String html;

  /// The page address if the caller knows it. Otherwise it is read from the
  /// saved HTML's metadata or filename.
  final String? sourceUrl;

  /// A page number from the caller, when known.
  final int? pageHint;
}

/// What the importer found in one file.
class SavedPagePreview {
  const SavedPagePreview({
    required this.input,
    required this.status,
    required this.accepted,
    required this.message,
    required this.pageNumber,
    required this.order,
    this.url,
    this.username,
    this.pseud,
    this.bookmarkCount = 0,
    this.withTags = 0,
    this.totalPages,
    this.totalBookmarks,
    this.duplicateOf,
    this.parsed,
    this.hash,
  });

  final SavedPageInput input;
  final SavedPageStatus status;

  /// True for a normal bookmarks page or a confirmed empty bookmark list that
  /// can go into the import.
  final bool accepted;

  /// Plain words about this file, for the preview.
  final String message;

  final int pageNumber;

  /// Position in the caller's list, before sorting.
  final int order;
  final String? url;
  final String? username;
  final String? pseud;
  final int bookmarkCount;
  final int withTags;
  final int? totalPages;
  final int? totalBookmarks;
  final String? duplicateOf;
  final ParsedBookmarkPage? parsed;
  final String? hash;

  bool get hasBookmarkTags => withTags > 0;
}

/// The checked and ordered result of a list of saved files.
class SavedPagesPlan {
  const SavedPagesPlan({
    required this.previews,
    required this.accepted,
    required this.duplicates,
    required this.outOfOrder,
    required this.missingPages,
    required this.totalBookmarks,
  });

  /// One result for every input file, in the caller's order.
  final List<SavedPagePreview> previews;

  /// The good pages, in page order. This is what the import should read.
  final List<SavedPagePreview> accepted;

  /// Number of files skipped as duplicates.
  final int duplicates;

  /// True when the good pages were given in a different order than their
  /// page numbers.
  final bool outOfOrder;

  /// Page numbers missing between the first and last good page.
  final List<int> missingPages;

  /// AO3's own total bookmark count, when a page showed it.
  final int? totalBookmarks;

  int get totalBookmarksToImport => accepted.fold<int>(
      0, (int sum, SavedPagePreview p) => sum + p.bookmarkCount);

  int get totalWithTags =>
      accepted.fold<int>(0, (int sum, SavedPagePreview p) => sum + p.withTags);

  bool get hasAccepted => accepted.isNotEmpty;
}

/// Reads saved bookmark pages with the same parser as automatic import.
class SavedPagesImporter {
  const SavedPagesImporter({this.parser = const Ao3Parser()});

  final Ao3Parser parser;

  SavedPagesPlan inspect(List<SavedPageInput> inputs) {
    final List<SavedPagePreview> previews = <SavedPagePreview>[];
    final List<SavedPagePreview> accepted = <SavedPagePreview>[];
    final Map<String, String> seenPageKeys = <String, String>{};
    final Map<String, String> seenHashes = <String, String>{};
    int? overallTotal;

    for (int index = 0; index < inputs.length; index++) {
      final SavedPageInput input = inputs[index];
      final String html = input.html;
      final String lower = html.toLowerCase();
      final String? url = input.sourceUrl ?? _sourceUrl(html);
      final String? urlError = _urlProblem(url);
      final Ao3AnswerKind answerKind = Ao3AnswerReader.kindOf(
        status: 200,
        headers: const <String, String>{},
        body: html,
        finalUrl: url ?? '',
      );

      // A file saved from another website can never be imported, even if it
      // happens to contain a link to AO3.
      if (url != null && url.trim().isNotEmpty && !Ao3Urls.isAo3Url(url)) {
        previews.add(_preview(
          input,
          index,
          page: input.pageHint ?? _pageFromName(input.name) ?? 1,
          status: SavedPageStatus.notAo3,
          accepted: false,
          message: 'This file is not an AO3 page. Choose a bookmarks page '
              'saved from archiveofourown.org.',
          url: url,
        ));
        continue;
      }
      if (urlError != null) {
        previews.add(_preview(
          input,
          index,
          page: input.pageHint ?? _pageFromName(input.name) ?? 1,
          status: SavedPageStatus.notBookmarksPage,
          accepted: false,
          message: urlError,
          url: url,
        ));
        continue;
      }

      // Cloudflare and AO3's own stop pages are shown as their own status.
      final SavedPageStatus? special = _specialStatus(answerKind);
      if (special != null) {
        previews.add(_preview(
          input,
          index,
          page: input.pageHint ?? _pageFromName(input.name) ?? 1,
          status: special,
          accepted: false,
          message: _specialMessage(special),
          url: url,
        ));
        continue;
      }

      if (!_looksLikeAo3(html, lower, url)) {
        previews.add(_preview(
          input,
          index,
          page: input.pageHint ?? _pageFromName(input.name) ?? 1,
          status: SavedPageStatus.notAo3,
          accepted: false,
          message: 'This file is not an AO3 page or not an AO3 bookmarks page.',
          url: url,
        ));
        continue;
      }

      final Ao3BookmarkAddress? address =
          url == null ? null : Ao3Urls.parseBookmarkAddress(url);
      final int pageNumber = address?.page ??
          input.pageHint ??
          _pageFromName(input.name) ??
          _pageFromHtml(html) ??
          1;
      final String? username = address?.username ??
          Ao3Identity.usernameFromPage(html) ??
          _userFromMarkup(html);
      final String? pseud = address?.pseud ?? _pseudFromMarkup(html);

      ParsedBookmarkPage parsed;
      try {
        parsed = parser.parseBookmarkPage(html, page: pageNumber);
      } on Ao3ParseException catch (error) {
        previews.add(_preview(
          input,
          index,
          page: pageNumber,
          status: SavedPageStatus.error,
          accepted: false,
          message: error.message,
          url: url,
          username: username,
          pseud: pseud,
        ));
        continue;
      } on Object catch (error) {
        previews.add(_preview(
          input,
          index,
          page: pageNumber,
          status: SavedPageStatus.error,
          accepted: false,
          message:
              'This file could not be read as an AO3 bookmarks page: $error',
          url: url,
          username: username,
          pseud: pseud,
        ));
        continue;
      }

      final SavedPageStatus pageStatus = _parsedStatus(parsed);
      if (pageStatus != SavedPageStatus.bookmarks &&
          pageStatus != SavedPageStatus.emptyList) {
        previews.add(_preview(
          input,
          index,
          page: pageNumber,
          status: pageStatus,
          accepted: false,
          message: _parsedMessage(pageStatus, parsed),
          url: url,
          username: username,
          pseud: pseud,
          parsed: parsed,
          totalPages: parsed.totalPages,
          totalBookmarks: parsed.totalBookmarks,
        ));
        continue;
      }

      if (parsed.unexpectedEmpty) {
        previews.add(_preview(
          input,
          index,
          page: pageNumber,
          status: SavedPageStatus.error,
          accepted: false,
          message: 'AO3 shows bookmarks for this list, but this file has no '
              'bookmark entries. It was not imported.',
          url: url,
          username: username,
          pseud: pseud,
          parsed: parsed,
          totalPages: parsed.totalPages,
          totalBookmarks: parsed.totalBookmarks,
        ));
        continue;
      }

      final String hash = sha256.convert(utf8.encode(html)).toString();
      final String pageKey =
          '${(username ?? '').toLowerCase()}\u0000${(pseud ?? '').toLowerCase()}\u0000$pageNumber';
      final String? sameHash = seenHashes[hash];
      final String? samePage = seenPageKeys[pageKey];
      if (sameHash != null || samePage != null) {
        previews.add(_preview(
          input,
          index,
          page: pageNumber,
          status: SavedPageStatus.duplicate,
          accepted: false,
          message: 'This is the same page as ${sameHash ?? samePage}. '
              'It is skipped.',
          url: url,
          username: username,
          pseud: pseud,
          parsed: parsed,
          totalPages: parsed.totalPages,
          totalBookmarks: parsed.totalBookmarks,
          duplicateOf: sameHash ?? samePage,
          hash: hash,
        ));
        continue;
      }
      seenHashes[hash] = input.name;
      seenPageKeys[pageKey] = input.name;

      final int withTags = parsed.bookmarks
          .where((ParsedBookmark b) => b.bookmarkTags.isNotEmpty)
          .length;
      final SavedPagePreview preview = _preview(
        input,
        index,
        page: pageNumber,
        status: pageStatus,
        accepted: true,
        message: pageStatus == SavedPageStatus.emptyList
            ? 'AO3 shows that this bookmark list is empty.'
            : '${parsed.bookmarks.length} bookmarks found, '
                '$withTags with bookmark tags.',
        url: url,
        username: username,
        pseud: pseud,
        bookmarkCount: parsed.bookmarks.length,
        withTags: withTags,
        parsed: parsed,
        totalPages: parsed.totalPages,
        totalBookmarks: parsed.totalBookmarks,
        hash: hash,
      );
      previews.add(preview);
      accepted.add(preview);
      if (parsed.totalBookmarks != null && parsed.totalBookmarks! > 0) {
        overallTotal ??= parsed.totalBookmarks;
      }
    }

    final List<SavedPagePreview> ordered = List<SavedPagePreview>.from(accepted)
      ..sort((SavedPagePreview a, SavedPagePreview b) {
        final int byPage = a.pageNumber.compareTo(b.pageNumber);
        return byPage != 0 ? byPage : a.order.compareTo(b.order);
      });
    bool outOfOrder = false;
    for (int i = 0; i < accepted.length; i++) {
      if (accepted[i].order != ordered[i].order) {
        outOfOrder = true;
        break;
      }
    }
    final Set<int> have =
        ordered.map((SavedPagePreview p) => p.pageNumber).toSet();
    final List<int> missing = <int>[];
    if (have.isNotEmpty) {
      final int last = have.reduce((int a, int b) => a > b ? a : b);
      for (int page = 1; page <= last; page++) {
        if (!have.contains(page)) {
          missing.add(page);
        }
      }
    }
    final int duplicates = previews
        .where((SavedPagePreview p) => p.status == SavedPageStatus.duplicate)
        .length;
    return SavedPagesPlan(
      previews: previews,
      accepted: ordered,
      duplicates: duplicates,
      outOfOrder: outOfOrder,
      missingPages: missing,
      totalBookmarks: overallTotal,
    );
  }

  static SavedPagePreview _preview(
    SavedPageInput input,
    int order, {
    required int page,
    required SavedPageStatus status,
    required bool accepted,
    required String message,
    String? url,
    String? username,
    String? pseud,
    int bookmarkCount = 0,
    int withTags = 0,
    int? totalPages,
    int? totalBookmarks,
    String? duplicateOf,
    ParsedBookmarkPage? parsed,
    String? hash,
  }) {
    return SavedPagePreview(
      input: input,
      status: status,
      accepted: accepted,
      message: message,
      pageNumber: page,
      order: order,
      url: url,
      username: username,
      pseud: pseud,
      bookmarkCount: bookmarkCount,
      withTags: withTags,
      totalPages: totalPages,
      totalBookmarks: totalBookmarks,
      duplicateOf: duplicateOf,
      parsed: parsed,
      hash: hash,
    );
  }

  static SavedPageStatus? _specialStatus(Ao3AnswerKind kind) {
    switch (kind) {
      case Ao3AnswerKind.challenge:
        return SavedPageStatus.challenge;
      case Ao3AnswerKind.rateLimited:
        return SavedPageStatus.rateLimited;
      case Ao3AnswerKind.blocked:
        return SavedPageStatus.blocked;
      case Ao3AnswerKind.signIn:
        return SavedPageStatus.signIn;
      default:
        return null;
    }
  }

  static SavedPageStatus _parsedStatus(ParsedBookmarkPage parsed) {
    if (parsed.isChallenge) {
      return SavedPageStatus.challenge;
    }
    if (parsed.isRateLimited) {
      return SavedPageStatus.rateLimited;
    }
    if (parsed.isBlocked) {
      return SavedPageStatus.blocked;
    }
    if (parsed.needsSignIn) {
      return SavedPageStatus.signIn;
    }
    if (parsed.notFound) {
      return SavedPageStatus.notFound;
    }
    if (parsed.isAdultNotice) {
      return SavedPageStatus.adultNotice;
    }
    if (parsed.isError) {
      return SavedPageStatus.error;
    }
    if (parsed.bookmarks.isEmpty) {
      return SavedPageStatus.emptyList;
    }
    return SavedPageStatus.bookmarks;
  }

  static String _parsedMessage(
      SavedPageStatus status, ParsedBookmarkPage parsed) {
    switch (status) {
      case SavedPageStatus.challenge:
        return 'This page has an AO3 browser check. Open AO3 in your browser, '
            'finish the check, and save the page again.';
      case SavedPageStatus.rateLimited:
        return 'AO3 asked to slow down. Wait, then save the page again.';
      case SavedPageStatus.blocked:
        return 'AO3 refused this page. It was not imported.';
      case SavedPageStatus.signIn:
        return 'This is the AO3 sign-in page, not a bookmarks page. Sign in '
            'and save the page again.';
      case SavedPageStatus.notFound:
        return 'AO3 could not find this bookmarks page.';
      case SavedPageStatus.adultNotice:
        return 'This is an AO3 adult-content notice, not a bookmarks page.';
      default:
        return 'This file is not a normal AO3 bookmarks page. It was not imported.';
    }
  }

  static String _specialMessage(SavedPageStatus status) => _parsedMessage(
      status, const ParsedBookmarkPage(bookmarks: <ParsedBookmark>[]));

  static String? _urlProblem(String? url) {
    if (url == null || url.trim().isEmpty) {
      return null;
    }
    if (!Ao3Urls.isAo3Url(url)) {
      return null; // Handled as notAo3 before this call.
    }
    if (!Ao3Urls.isBookmarkUrl(url)) {
      return 'This is an AO3 page, but not a user bookmarks page. '
          'Choose a page from /users/<name>/bookmarks.';
    }
    return null;
  }

  static bool _looksLikeAo3(String html, String lower, String? url) {
    if (url != null && Ao3Urls.isAo3Url(url)) {
      return true;
    }
    if (lower.contains('archiveofourown.org')) {
      return true;
    }
    if (lower.contains('bookmarks-index')) {
      return true;
    }
    if (lower.contains('id="greeting"') && lower.contains('/users/')) {
      return true;
    }
    return lower.contains('li class="bookmark') && lower.contains('/works/');
  }

  static String? _sourceUrl(String html) {
    final RegExpMatch? saved = RegExp(
      r'<!--\s*saved from url=\(\d+\)(\S+?)\s*-->',
      caseSensitive: false,
    ).firstMatch(html);
    if (saved != null) {
      final String url = saved.group(1)!.replaceAll('&amp;', '&');
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return url;
      }
    }
    final Document doc = html_parser.parse(html);
    for (final Element link in doc.querySelectorAll(
      'link[rel="canonical"], meta[property="og:url"], meta[name="twitter:url"]',
    )) {
      final String raw =
          (link.attributes['href'] ?? link.attributes['content'] ?? '').trim();
      if (raw.isNotEmpty &&
          (raw.startsWith('http://') || raw.startsWith('https://'))) {
        return raw;
      }
    }
    final Element? base = doc.querySelector('base[href]');
    final String? baseHref = base?.attributes['href']?.trim();
    if (baseHref != null &&
        (baseHref.startsWith('http://') || baseHref.startsWith('https://'))) {
      return baseHref;
    }
    return null;
  }

  static int? _pageFromName(String name) {
    final String clean = name.replaceAll('\\', '/').split('/').last;
    final List<RegExp> patterns = <RegExp>[
      RegExp(r'[?&]page=(\d+)', caseSensitive: false),
      RegExp(r'page[\s_-]*(\d+)', caseSensitive: false),
      RegExp(r'bookmarks?[\s_-]*(\d+)(?:\.[a-z0-9]+)?$', caseSensitive: false),
      RegExp(r'\((\d+)\)'),
    ];
    for (final RegExp pattern in patterns) {
      final RegExpMatch? match = pattern.firstMatch(clean);
      if (match != null) {
        final int? page = int.tryParse(match.group(1)!);
        if (page != null && page > 0) {
          return page;
        }
      }
    }
    return null;
  }

  static int? _pageFromHtml(String html) {
    final Document doc = html_parser.parse(html);
    final List<Element> current = <Element>[
      ...doc.querySelectorAll(
        '.pagination .current, .pagination [aria-current="page"], '
        'ol.pagy .current, .pager .current',
      ),
    ];
    for (final Element element in current) {
      final int? page = int.tryParse(element.text.trim());
      if (page != null && page > 0) {
        return page;
      }
    }
    return null;
  }

  static String? _userFromMarkup(String html) {
    final Document doc = html_parser.parse(html);
    for (final Element link in doc.querySelectorAll('a[href*="/bookmarks"]')) {
      final String href = link.attributes['href'] ?? '';
      final String full = Ao3Urls.absolute(href);
      final Ao3BookmarkAddress? address = Ao3Urls.parseBookmarkAddress(full);
      if (address != null) {
        return address.username;
      }
    }
    return null;
  }

  static String? _pseudFromMarkup(String html) {
    final Document doc = html_parser.parse(html);
    for (final Element link in doc.querySelectorAll('a[href*="/bookmarks"]')) {
      final String href = link.attributes['href'] ?? '';
      final String full = Ao3Urls.absolute(href);
      final Ao3BookmarkAddress? address = Ao3Urls.parseBookmarkAddress(full);
      if (address?.pseud != null) {
        return address!.pseud;
      }
    }
    return null;
  }
}
