/// Reads one page of an author's works on AO3.
///
/// The page is the same list AO3 shows a reader. Every part here is tolerant:
/// a broken row is left out of the list, and a missing figure is null, so one
/// odd fic never hides the others on the page.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// One fic in an author's catalog.
class AuthorPageItem {
  const AuthorPageItem({
    required this.ao3Id,
    required this.title,
    this.fandoms = '',
    this.wordCount,
    this.chaptersPosted,
    this.chaptersTotal,
    this.isComplete = false,
  });

  /// The fic id on AO3, for example "1234567".
  final String ao3Id;

  final String title;

  /// The fandom names on the row, joined with a comma. Empty when AO3 shows
  /// none.
  final String fandoms;

  final int? wordCount;
  final int? chaptersPosted;

  /// Null when AO3 writes "?" for the number of chapters.
  final int? chaptersTotal;

  /// True when every chapter is posted.
  final bool isComplete;
}

/// One page of an author's catalog, as read from AO3.
class ParsedAuthorPage {
  const ParsedAuthorPage({
    this.authorName = '',
    this.items = const <AuthorPageItem>[],
    this.hasNextPage = false,
    this.notFound = false,
  });

  /// The name AO3 shows at the top of the page. Empty when the page did not
  /// say it.
  final String authorName;

  final List<AuthorPageItem> items;

  /// True when AO3 offers a next page.
  final bool hasNextPage;

  /// True when AO3 says it cannot find this author.
  final bool notFound;
}

/// The reader for an author's works page.
class AuthorPageParser {
  const AuthorPageParser();

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _workHref = RegExp(r'/works/(\d+)');
  static final RegExp _chapterPair = RegExp(r'(\d+)\s*/\s*(\d+|\?)');

  ParsedAuthorPage parse(String html) {
    final Document doc = html_parser.parse(html);
    final String text = _clean(doc.body?.text ?? '');
    if (text.contains("couldn't find the page") ||
        text.contains('could not find the page')) {
      return const ParsedAuthorPage(notFound: true);
    }

    final List<AuthorPageItem> items = <AuthorPageItem>[];
    for (final Element blurb in doc.querySelectorAll('li.work.blurb')) {
      final AuthorPageItem? item = _item(blurb);
      if (item != null) {
        items.add(item);
      }
    }

    return ParsedAuthorPage(
      authorName: _authorName(doc),
      items: items,
      hasNextPage: _hasNextPage(doc),
    );
  }

  AuthorPageItem? _item(Element blurb) {
    final Element? link =
        blurb.querySelector('h4.heading a[href*="/works/"]') ??
            blurb.querySelector('a[href*="/works/"]');
    final String href = link?.attributes['href'] ?? '';
    final String? ao3Id = _workHref.firstMatch(href)?.group(1) ??
        _workHref.firstMatch(blurb.id)?.group(1);
    if (ao3Id == null) {
      return null;
    }
    final String title = _clean(link?.text ?? '');
    if (title.isEmpty) {
      return null;
    }

    final String fandoms = <String>[
      for (final Element tag in blurb.querySelectorAll('h5.fandoms a.tag'))
        if (_clean(tag.text).isNotEmpty) _clean(tag.text),
    ].join(', ');

    final Map<String, String> stats = _stats(blurb);
    final int? words = _number(stats['words']);
    int? posted;
    int? total;
    final RegExpMatch? chapters =
        _chapterPair.firstMatch(stats['chapters'] ?? '');
    if (chapters != null) {
      posted = int.tryParse(chapters.group(1) ?? '');
      total = int.tryParse(chapters.group(2) ?? '');
    }
    final bool complete =
        (total != null && total > 0 && posted != null && posted >= total) ||
            blurb.querySelector('.complete') != null;

    return AuthorPageItem(
      ao3Id: ao3Id,
      title: title,
      fandoms: fandoms,
      wordCount: words,
      chaptersPosted: posted,
      chaptersTotal: total,
      isComplete: complete,
    );
  }

  /// The figures under a row: "Words: 1,234", "Chapters: 2/5".
  Map<String, String> _stats(Element blurb) {
    final Map<String, String> stats = <String, String>{};
    final Element? list = blurb.querySelector('dl.stats');
    if (list == null) {
      return stats;
    }
    String? last;
    for (final Element child in list.children) {
      final String tag = child.localName ?? '';
      if (tag == 'dt') {
        last = _clean(child.text).toLowerCase().replaceAll(':', '');
      } else if (tag == 'dd' && last != null) {
        stats[last] = _clean(child.text);
      }
    }
    return stats;
  }

  String _authorName(Document doc) {
    for (final String selector in <String>[
      '.user h2.heading',
      '.user h2',
      'h2.heading',
    ]) {
      final String name = _clean(doc.querySelector(selector)?.text ?? '');
      if (name.isNotEmpty) {
        return name;
      }
    }
    return '';
  }

  bool _hasNextPage(Document doc) {
    return doc.querySelector('.pagination a[rel="next"]') != null ||
        doc.querySelector('.pagination li.next a') != null;
  }

  static int? _number(String? text) {
    if (text == null) {
      return null;
    }
    final String digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return null;
    }
    return int.tryParse(digits);
  }

  static String _clean(String text) => text.replaceAll(_spaces, ' ').trim();
}
