/// Reads AO3 pages into the small data classes in [parsed].
///
/// The app never trusts a page to look the same twice, so every part here is
/// tolerant: a missing block gives null or an empty list, and only a page that
/// is clearly not the page we asked for raises [Ao3ParseException].
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../models/enums.dart';
import '../ao3_urls.dart';
import 'parsed.dart';

class Ao3Parser {
  const Ao3Parser();

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _digits = RegExp(r'\d+');

  /// One page of my bookmark list.
  ParsedBookmarkPage parseBookmarkPage(String html, {int page = 1}) {
    final Document doc = _document(html);
    final int? totalPages = _totalPages(doc, page);
    final int? totalBookmarks = _totalBookmarks(doc);

    if (needsSignIn(html)) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        needsSignIn: true,
      );
    }

    final List<Element> items = doc.querySelectorAll('li.bookmark');
    if (items.isEmpty) {
      final String text = _text(doc.body);
      if (text.contains("couldn't find the page") ||
          text.contains('could not find the page')) {
        return ParsedBookmarkPage(
          bookmarks: const <ParsedBookmark>[],
          page: page,
          notFound: true,
        );
      }
      if (doc.querySelector('.bookmarks-index') != null ||
          totalBookmarks != null) {
        return ParsedBookmarkPage(
          bookmarks: const <ParsedBookmark>[],
          page: page,
          totalPages: totalPages,
          totalBookmarks: totalBookmarks,
        );
      }
      throw const Ao3ParseException(
        'This page is not a bookmark list. AO3 may have changed its pages.',
      );
    }

    return ParsedBookmarkPage(
      bookmarks: items.map(_bookmarkFrom).toList(),
      page: page,
      totalPages: totalPages,
      totalBookmarks: totalBookmarks,
    );
  }

  /// The work's own page: every tag group, the rating and the series.
  ParsedWorkDetails parseWorkPage(String html) {
    final Document doc = _document(html);
    final String text = _text(doc.body);
    // Only AO3's own "page not found" words count as a missing work. An
    // adult-content warning is a page the app could not read, not a work that
    // AO3 has removed, so it must never set the "removed" flag.
    final bool missing = text.contains("couldn't find the page") ||
        text.contains('could not find the page');
    final Element? titleElement =
        doc.querySelector('h2.title') ?? doc.querySelector('.work .title');
    if (titleElement == null) {
      if (missing) {
        return const ParsedWorkDetails(title: '', isDeleted: true);
      }
      throw const Ao3ParseException('This page is not a work page.');
    }

    final List<ParsedAuthor> authors = _authorsFrom(
      doc.querySelectorAll('h3.byline a, h3.byline, .byline a'),
    );
    final Element? seriesBlock = doc.querySelector('.series');
    final bool restricted =
        text.contains('only available to registered users') ||
            text.contains('This work is only available to registered users');

    return ParsedWorkDetails(
      title: _text(titleElement),
      authors: authors,
      summary: _textOrNull(
        doc.querySelector('.summary .userstuff') ??
            doc.querySelector('.userstuff.summary'),
      ),
      rating: _firstTagText(doc, 'dd.rating'),
      warnings: _tagGroup(doc, 'dd.warning', TagKind.warning),
      fandoms: _tagGroup(doc, 'dd.fandom', TagKind.fandom),
      relationships: _tagGroup(doc, 'dd.relationship', TagKind.relationship),
      characters: _tagGroup(doc, 'dd.character', TagKind.character),
      freeformTags: _tagGroup(doc, 'dd.freeform', TagKind.freeform),
      language: _textOrNull(doc.querySelector('dd.language')),
      wordCount: _numberOf(_textOrNull(doc.querySelector('dd.words'))),
      chaptersPosted:
          _chapters(_textOrNull(doc.querySelector('dd.chapters')))?.posted,
      chaptersTotal:
          _chapters(_textOrNull(doc.querySelector('dd.chapters')))?.total,
      isComplete: _isComplete(doc),
      lastUpdated: _lastUpdated(doc),
      kudos: _numberOf(_textOrNull(doc.querySelector('dd.kudos'))),
      hits: _numberOf(_textOrNull(doc.querySelector('dd.hits'))),
      bookmarks: _numberOf(_textOrNull(doc.querySelector('dd.bookmarks'))),
      comments: _numberOf(_textOrNull(doc.querySelector('dd.comments'))),
      collections: _numberOf(_textOrNull(doc.querySelector('dd.collections'))),
      seriesName: _seriesName(seriesBlock),
      seriesUrl: _seriesUrl(seriesBlock),
      seriesId: _seriesId(seriesBlock),
      seriesPosition: _seriesPosition(seriesBlock),
      isRestricted: restricted && authors.isEmpty,
      isDeleted: false,
    );
  }

  /// One page of my history.
  ParsedHistoryPage parseHistoryPage(String html, {int page = 1}) {
    final Document doc = _document(html);
    final int? totalPages = _totalPages(doc, page);
    if (needsSignIn(html)) {
      return ParsedHistoryPage(
        entries: const <ParsedHistoryEntry>[],
        page: page,
        totalPages: totalPages,
        needsSignIn: true,
      );
    }
    final String text = _text(doc.body).toLowerCase();
    if (text.contains('turned off your history') ||
        text.contains('you have disabled your history') ||
        text.contains('history is turned off')) {
      return ParsedHistoryPage(
        entries: const <ParsedHistoryEntry>[],
        page: page,
        historyIsOff: true,
      );
    }

    final List<Element> items =
        doc.querySelectorAll('li.work, ol.reading > li');
    return ParsedHistoryPage(
      entries: items.map(_historyEntryFrom).toList(),
      page: page,
      totalPages: totalPages,
    );
  }

  /// True when AO3 showed a log-in page instead of the page we asked for.
  bool needsSignIn(String html) {
    final Document doc = _document(html);
    if (doc.querySelector('form#new_user, #new_user, form.login, #login') !=
        null) {
      return true;
    }
    final String text = _text(doc.body).toLowerCase();
    if (text.contains('please log in') || text.contains('please sign in')) {
      return true;
    }
    final bool signedOutNotice = doc.querySelector('.logged-out') != null;
    return signedOutNotice &&
        doc.querySelector('li.bookmark') == null &&
        doc.querySelector('li.work') == null;
  }

  Document _document(String html) => html_parser.parse(html);

  // ---------------------------------------------------------------- bookmarks

  ParsedBookmark _bookmarkFrom(Element item) {
    final Element? heading = item.querySelector('.header h4.heading') ??
        item.querySelector('h4.heading');
    final Element? workLink = _firstWorkLink(item, heading);
    final String href = workLink?.attributes['href'] ?? '';
    final String? ao3Id = Ao3Urls.workIdFromUrl(href);
    final String fullUrl = href.isEmpty ? '' : Ao3Urls.absolute(href);
    // An external work links to /external_works/<id> or to a site outside AO3.
    // A series link is not an external bookmark.
    final bool external = ao3Id == null &&
        href.isNotEmpty &&
        (fullUrl.contains('/external_works/') || !Ao3Urls.isAo3Url(fullUrl));
    final Element? user =
        item.querySelector('.user.module') ?? item.querySelector('.user');

    final String? chapters = _textOrNull(item.querySelector('dd.chapters'));
    final _Chapters? parts = _chapters(chapters);
    final String status = _textOrNull(item.querySelector('dd.status')) ?? '';
    final Element? seriesBlock =
        item.querySelector('.series') ?? item.querySelector('h6');
    final String userStatus = _text(
        user?.querySelector('p.status') ?? user?.querySelector('.status'));
    final bool isPrivate = item.classes.contains('private') ||
        item.classes.contains('private-bookmark') ||
        user?.querySelector('.private') != null ||
        userStatus.contains('Private Bookmark');
    final bool isRec = item.classes.contains('rec') ||
        user?.querySelector('.rec') != null ||
        userStatus.contains('Rec');

    return ParsedBookmark(
      workUrl: fullUrl,
      ao3Id: ao3Id,
      title: _titleOf(workLink, heading),
      authors: _authorsFrom(item.querySelectorAll('a[rel=author]')),
      summary: _textOrNull(item.querySelector('.summary .userstuff') ??
          item.querySelector('blockquote.summary') ??
          item.querySelector('.blurb .summary')),
      wordCount: _numberOf(_textOrNull(item.querySelector('dd.words'))),
      chaptersPosted: parts?.posted,
      chaptersTotal: parts?.total,
      workStatusText: status.isEmpty ? null : status,
      // The work's own date is in the header. The bookmark date is a separate
      // line in my bookmark block, so it must never stand in for this one.
      lastUpdated: _parseDateKeepOrder(
        _textOrNull(item.querySelector('.header .datetime')),
      ),
      tags: _bookmarkTags(item),
      bookmarkTags: _bookmarkerTags(user),
      bookmarkNotes: _notesText(
        user?.querySelector('blockquote.userstuff.notes') ??
            user?.querySelector('blockquote.userstuff'),
      ),
      bookmarkId: _bookmarkId(item),
      isPrivate: isPrivate,
      isRec: isRec,
      bookmarkCollections: _collections(user),
      bookmarkedAt: _parseDateKeepOrder(
        _textOrNull(user?.querySelector('p.datetime') ??
            user?.querySelector('.datetime')),
      ),
      isExternal: external,
      isRestricted: _text(item).contains('only available to registered users'),
      seriesName: _seriesName(seriesBlock),
      seriesUrl: _seriesUrl(seriesBlock),
      seriesId: _seriesId(seriesBlock),
      seriesPosition: _seriesPosition(seriesBlock),
    );
  }

  Element? _firstWorkLink(Element item, Element? heading) {
    final Element? inHeading = heading?.querySelector('a[href*="/works/"]');
    if (inHeading != null) {
      return inHeading;
    }
    final Element? anyWork = item.querySelector('a[href*="/works/"]');
    if (anyWork != null) {
      return anyWork;
    }
    // An external bookmark links to /external_works/<id> or away from AO3.
    final Element? externalWork =
        item.querySelector('a[href*="/external_works/"]');
    if (externalWork != null) {
      return externalWork;
    }
    return heading?.querySelector('a');
  }

  String _titleOf(Element? link, Element? heading) {
    final String direct = _text(link);
    if (direct.isNotEmpty) {
      return direct;
    }
    final String headingText = _text(heading);
    final int byAt = headingText.toLowerCase().lastIndexOf(' by ');
    return byAt > 0 ? headingText.substring(0, byAt).trim() : headingText;
  }

  List<ParsedTag> _bookmarkTags(Element item) {
    final List<ParsedTag> tags = <ParsedTag>[];
    void add(ParsedTag tag) {
      if (tag.name.isNotEmpty &&
          !tags
              .any((ParsedTag t) => t.name == tag.name && t.kind == tag.kind)) {
        tags.add(tag);
      }
    }

    // The work's own tags live in the header block. My bookmark tags live in
    // the .user.module block, so never read tags outside the header here.
    final Element? header = item.querySelector('.header');
    if (header == null) {
      return tags;
    }
    final Element? fandoms = header.querySelector('h5.fandoms');
    if (fandoms != null) {
      for (final Element link in fandoms.querySelectorAll('a')) {
        add(ParsedTag(_text(link), TagKind.fandom));
      }
    }
    for (final Element list in header.querySelectorAll('ul.tags')) {
      for (final Element entry in list.querySelectorAll('li')) {
        final TagKind? kind = _kindOf(entry.classes);
        if (kind == null) {
          continue;
        }
        for (final Element link in entry.querySelectorAll('a')) {
          add(ParsedTag(_text(link), kind));
        }
      }
    }
    return tags;
  }

  List<String> _bookmarkerTags(Element? user) {
    if (user == null) {
      return const <String>[];
    }
    final List<String> names = <String>[];
    final Set<String> seen = <String>{};
    for (final Element block in user.querySelectorAll('ul.tags')) {
      for (final Element link in block.querySelectorAll('a')) {
        final String name = _text(link);
        if (name.isNotEmpty && seen.add(name.toLowerCase())) {
          names.add(name);
        }
      }
    }
    return names;
  }

  String? _notesText(Element? element) {
    if (element == null) {
      return null;
    }
    // `<br>` and separate paragraphs or list items are line breaks. Plain
    // `element.text` joins them with no space.
    final StringBuffer buffer = StringBuffer();
    const Set<String> blocks = <String>{
      'p',
      'div',
      'li',
      'blockquote',
      'h1',
      'h2',
      'h3',
      'h4',
      'h5',
      'h6',
    };
    void addBreak() {
      if (buffer.isNotEmpty && !buffer.toString().endsWith('\n')) {
        buffer.write('\n');
      }
    }

    void walk(Node node) {
      if (node is Text) {
        buffer.write(node.data);
        return;
      }
      if (node is Element) {
        final String tag = node.localName ?? '';
        if (tag == 'br') {
          buffer.write('\n');
          return;
        }
        final bool block = blocks.contains(tag);
        if (block) {
          addBreak();
        }
        for (final Node child in node.nodes) {
          walk(child);
        }
        if (block) {
          addBreak();
        }
        return;
      }
      for (final Node child in node.nodes) {
        walk(child);
      }
    }

    for (final Node child in element.nodes) {
      walk(child);
    }
    final String raw = buffer.toString().replaceAll('\r\n', '\n');
    final List<String> lines = raw.split('\n').map((String line) {
      return line.replaceAll(_spaces, ' ').trim();
    }).toList();
    while (lines.isNotEmpty && lines.first.isEmpty) {
      lines.removeAt(0);
    }
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeAt(lines.length - 1);
    }
    final String text = lines.join('\n').trim();
    return text.isEmpty ? null : text;
  }

  String? _collections(Element? user) {
    if (user == null) {
      return null;
    }
    // AO3 shows collections as a heading or dt "Bookmarker's Collections:"
    // followed by a list of links.
    final Element? line = user.querySelector('.collections');
    if (line != null) {
      final String cleaned =
          _text(line).replaceFirst(RegExp('^Collections?:?\\s*'), '');
      return cleaned.isEmpty ? null : cleaned;
    }
    final List<Element> labels = user.querySelectorAll('dt, h6.meta, h6');
    for (final Element label in labels) {
      if (!_text(label).toLowerCase().contains('collections')) {
        continue;
      }
      final Element? list = label.nextElementSibling?.querySelector('ul') ??
          label.nextElementSibling;
      if (list == null) {
        continue;
      }
      final List<String> names = <String>[];
      for (final Element link in list.querySelectorAll('a')) {
        final String name = _text(link);
        if (name.isNotEmpty) {
          names.add(name);
        }
      }
      if (names.isNotEmpty) {
        return names.join(', ');
      }
    }
    return null;
  }

  String? _bookmarkId(Element item) {
    final String? id = item.attributes['id'];
    if (id == null) {
      return null;
    }
    final RegExpMatch? match = _digits.firstMatch(id);
    return match?.group(0);
  }

  // ---------------------------------------------------------------- work page

  List<ParsedTag> _tagGroup(Document doc, String selector, TagKind kind) {
    final Element? block = doc.querySelector(selector);
    if (block == null) {
      return const <ParsedTag>[];
    }
    final List<ParsedTag> tags = <ParsedTag>[];
    for (final Element link in block.querySelectorAll('a')) {
      final String name = _text(link);
      if (name.isNotEmpty) {
        tags.add(ParsedTag(name, kind));
      }
    }
    return tags;
  }

  String? _firstTagText(Document doc, String selector) {
    final Element? block = doc.querySelector(selector);
    if (block == null) {
      return null;
    }
    final String text = _text(block.querySelector('a') ?? block);
    return text.isEmpty ? null : text;
  }

  bool _isComplete(Document doc) {
    final String status = _textOrNull(doc.querySelector('dd.status')) ?? '';
    if (status.toLowerCase().contains('complete work')) {
      return true;
    }
    if (status.toLowerCase().contains('progress')) {
      return false;
    }
    final _Chapters? parts =
        _chapters(_textOrNull(doc.querySelector('dd.chapters')));
    return parts != null &&
        parts.total != null &&
        parts.total! > 0 &&
        parts.posted != null &&
        parts.posted! >= parts.total!;
  }

  DateTime? _lastUpdated(Document doc) {
    final List<Element> terms = doc.querySelectorAll('dt');
    for (final Element term in terms) {
      if (_text(term).toLowerCase().startsWith('updated')) {
        final DateTime? date =
            _parseDateKeepOrder(_text(term.nextElementSibling));
        if (date != null) {
          return date;
        }
      }
    }
    return _parseDateKeepOrder(_textOrNull(doc.querySelector('dd.status')));
  }

  String? _seriesName(Element? block) {
    if (block == null) {
      return null;
    }
    final Element? link = block.querySelector('a[href*="/series/"]');
    final String name = _text(link);
    return name.isEmpty ? null : name;
  }

  String? _seriesUrl(Element? block) {
    final Element? link = block?.querySelector('a[href*="/series/"]');
    final String? href = link?.attributes['href'];
    return href == null ? null : Ao3Urls.absolute(href);
  }

  String? _seriesId(Element? block) {
    final String? url = _seriesUrl(block);
    return url == null ? null : Ao3Urls.seriesIdFromUrl(url);
  }

  int? _seriesPosition(Element? block) {
    if (block == null) {
      return null;
    }
    final RegExpMatch? match = RegExp(r'Part\s+(\d+)').firstMatch(_text(block));
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  // ------------------------------------------------------------------ history

  ParsedHistoryEntry _historyEntryFrom(Element item) {
    final Element? link = item.querySelector('h4.heading a[href*="/works/"]') ??
        item.querySelector('a[href*="/works/"]');
    final String href = link?.attributes['href'] ?? '';
    final String chapterText =
        _textOrNull(item.querySelector('.chapter')) ?? '';
    final RegExpMatch? chapterMatch =
        RegExp(r'Chapter\s+(\d+)').firstMatch(chapterText);
    final String visited = _textOrNull(item.querySelector('.datetime')) ?? '';
    return ParsedHistoryEntry(
      workUrl: href.isEmpty ? '' : Ao3Urls.absolute(href),
      ao3Id: Ao3Urls.workIdFromUrl(href),
      title: _text(link),
      authors: _authorsFrom(item.querySelectorAll('a[rel=author]')),
      visitedAt: _dateInside(visited),
      chapter:
          chapterMatch == null ? null : int.tryParse(chapterMatch.group(1)!),
    );
  }

  // ------------------------------------------------------------------ helpers

  /// AO3's header count, for example "1 - 20 of 234 Bookmarks" or
  /// "234 Bookmarks". Null when the page does not show a count.
  int? _totalBookmarks(Document doc) {
    final Iterable<Element> blocks = <Element>[
      ...doc.querySelectorAll('h1, h2, h3, .bookmarks-index .heading'),
    ];
    int? fromText(String text) {
      final RegExpMatch? of = RegExp(
        r'of\s+([\d,]+)\s+Bookmarks?\b',
        caseSensitive: false,
      ).firstMatch(text);
      if (of != null) {
        return int.tryParse(of.group(1)!.replaceAll(',', ''));
      }
      final RegExpMatch? only = RegExp(
        r'^\s*([\d,]+)\s+Bookmarks?\b',
        caseSensitive: false,
      ).firstMatch(text);
      if (only != null) {
        return int.tryParse(only.group(1)!.replaceAll(',', ''));
      }
      return null;
    }

    for (final Element block in blocks) {
      final int? count = fromText(_text(block));
      if (count != null) {
        return count;
      }
    }
    return null;
  }

  int? _totalPages(Document doc, int page) {
    final Element? pagination =
        doc.querySelector('.pagination') ?? doc.querySelector('ol.pagination');
    if (pagination == null) {
      return null;
    }
    int highest = page;
    for (final Element link in pagination.querySelectorAll('a, span')) {
      final String text = _text(link);
      final int? number = int.tryParse(text);
      if (number != null && number > highest) {
        highest = number;
      }
    }
    return highest;
  }

  List<ParsedAuthor> _authorsFrom(List<Element> elements) {
    final List<ParsedAuthor> authors = <ParsedAuthor>[];
    for (final Element element in elements) {
      if (element.localName == 'a') {
        final String name = _text(element);
        if (name.isNotEmpty) {
          authors.add(
              ParsedAuthor(name, _absoluteOrNull(element.attributes['href'])));
        }
        continue;
      }
      for (final Element link in element.querySelectorAll('a')) {
        final String name = _text(link);
        if (name.isNotEmpty) {
          authors.add(
              ParsedAuthor(name, _absoluteOrNull(link.attributes['href'])));
        }
      }
    }
    // The same link can be picked up twice by the looser selectors.
    final List<ParsedAuthor> unique = <ParsedAuthor>[];
    for (final ParsedAuthor author in authors) {
      if (!unique.any((ParsedAuthor a) => a.name == author.name)) {
        unique.add(author);
      }
    }
    return unique;
  }

  String? _absoluteOrNull(String? href) {
    if (href == null || href.trim().isEmpty) {
      return null;
    }
    return Ao3Urls.absolute(href);
  }

  TagKind? _kindOf(Set<String> classes) {
    if (classes.contains('fandoms') || classes.contains('fandom')) {
      return TagKind.fandom;
    }
    if (classes.contains('relationships') || classes.contains('relationship')) {
      return TagKind.relationship;
    }
    if (classes.contains('characters') || classes.contains('character')) {
      return TagKind.character;
    }
    if (classes.contains('warnings') || classes.contains('warning')) {
      return TagKind.warning;
    }
    if (classes.contains('freeforms') || classes.contains('freeform')) {
      return TagKind.freeform;
    }
    return null;
  }

  _Chapters? _chapters(String? raw) {
    if (raw == null) {
      return null;
    }
    final List<String> parts = raw.split('/');
    if (parts.isEmpty) {
      return null;
    }
    final int? posted =
        int.tryParse(_digits.firstMatch(parts.first)?.group(0) ?? '');
    int? total;
    if (parts.length > 1) {
      final String second = parts[1].trim();
      total = second.contains('?') ? 0 : int.tryParse(second);
    }
    if (posted == null && total == null) {
      return null;
    }
    return _Chapters(posted, total);
  }

  int? _numberOf(String? raw) {
    if (raw == null) {
      return null;
    }
    final String digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return null;
    }
    return int.tryParse(digits);
  }

  /// Dates on AO3 come as "2026-03-04", "04 Mar 2026" or "March 4, 2026".
  DateTime? _parseDateKeepOrder(String? raw) {
    if (raw == null) {
      return null;
    }
    final String text = raw.trim();
    final RegExpMatch? iso =
        RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
    if (iso != null) {
      return DateTime.tryParse(iso.group(0)!);
    }
    const List<String> months = <String>[
      'jan',
      'feb',
      'mar',
      'apr',
      'may',
      'jun',
      'jul',
      'aug',
      'sep',
      'oct',
      'nov',
      'dec',
    ];
    final RegExpMatch? dayFirst =
        RegExp(r'(\d{1,2})\s+([A-Za-z]{3,9})\.?\s+(\d{4})').firstMatch(text);
    if (dayFirst != null) {
      final int month =
          months.indexOf(dayFirst.group(2)!.toLowerCase().substring(0, 3)) + 1;
      if (month > 0) {
        return DateTime.tryParse(
          '${dayFirst.group(3)}-${month.toString().padLeft(2, '0')}-'
          '${dayFirst.group(1)!.padLeft(2, '0')}',
        );
      }
    }
    final RegExpMatch? monthFirst =
        RegExp(r'([A-Za-z]{3,9})\.?\s+(\d{1,2}),?\s+(\d{4})').firstMatch(text);
    if (monthFirst != null) {
      final int month =
          months.indexOf(monthFirst.group(1)!.toLowerCase().substring(0, 3)) +
              1;
      if (month > 0) {
        return DateTime.tryParse(
          '${monthFirst.group(3)}-${month.toString().padLeft(2, '0')}-'
          '${monthFirst.group(2)!.padLeft(2, '0')}',
        );
      }
    }
    return null;
  }

  /// Finds a date inside a sentence, for example "Last visited 04 Mar 2026".
  DateTime? _dateInside(String text) {
    final RegExpMatch? iso = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(text);
    if (iso != null) {
      return DateTime.tryParse(iso.group(0)!);
    }
    final RegExpMatch? words =
        RegExp(r'\d{1,2}\s+[A-Za-z]{3,9}\.?\s+\d{4}').firstMatch(text);
    if (words != null) {
      return _parseDateKeepOrder(words.group(0));
    }
    final RegExpMatch? monthFirst =
        RegExp(r'[A-Za-z]{3,9}\.?\s+\d{1,2},?\s+\d{4}').firstMatch(text);
    if (monthFirst != null) {
      return _parseDateKeepOrder(monthFirst.group(0));
    }
    return null;
  }

  String _text(Element? element) {
    if (element == null) {
      return '';
    }
    return element.text.replaceAll(_spaces, ' ').trim();
  }

  String? _textOrNull(Element? element) {
    if (element == null) {
      return null;
    }
    final String text = _text(element);
    return text.isEmpty ? null : text;
  }
}

/// Chapters posted and total, read from "3/10" or "3/?".
class _Chapters {
  const _Chapters(this.posted, this.total);

  final int? posted;
  final int? total;
}
