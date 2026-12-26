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
import '../fetch/ao3_answer.dart';
import 'parsed.dart';

class Ao3Parser {
  const Ao3Parser();

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _digits = RegExp(r'\d+');

  /// One page of a bookmark list, for any AO3 user or pseud.
  ParsedBookmarkPage parseBookmarkPage(String html, {int page = 1}) {
    final Document doc = _document(html);
    final int? totalPages = _totalPages(doc, page);
    final int? totalBookmarks = _totalBookmarks(doc);
    final Ao3AnswerKind kind = Ao3AnswerReader.kindOf(
      status: 200,
      headers: const <String, String>{},
      body: html,
    );

    // A check, a block or a rate limit is not a bookmark list. Report it with
    // a clear flag so an import stops instead of treating it as empty.
    if (kind == Ao3AnswerKind.challenge) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        isChallenge: true,
        isError: true,
      );
    }
    if (kind == Ao3AnswerKind.blocked) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        isBlocked: true,
        isError: true,
      );
    }
    if (kind == Ao3AnswerKind.rateLimited) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        isRateLimited: true,
        isError: true,
      );
    }

    if (kind == Ao3AnswerKind.signIn || needsSignIn(html)) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        needsSignIn: true,
      );
    }

    final String text = _text(doc.body);
    if (text.contains("couldn't find the page") ||
        text.contains('could not find the page')) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        notFound: true,
      );
    }
    if (isAdultContentNotice(html)) {
      return ParsedBookmarkPage(
        bookmarks: const <ParsedBookmark>[],
        page: page,
        totalPages: totalPages,
        totalBookmarks: totalBookmarks,
        isAdultNotice: true,
        isError: true,
      );
    }

    final List<Element> items = _bookmarkItems(doc);
    if (items.isEmpty) {
      final bool hasList = _hasBookmarkList(doc);
      final bool saysEmpty = _saysEmpty(doc, text, totalBookmarks);
      if (doc.querySelector('.bookmarks-index') != null ||
          totalBookmarks != null ||
          saysEmpty) {
        return ParsedBookmarkPage(
          bookmarks: const <ParsedBookmark>[],
          page: page,
          totalPages: totalPages,
          totalBookmarks: totalBookmarks,
          // An empty list is confirmed only when AO3 shows zero (or says no
          // bookmarks) or shows the real list with no count and no pager that
          // promises bookmarks. A page with a count or pages is never empty.
          isEmptyConfirmed: saysEmpty ||
              (hasList && totalBookmarks == null && totalPages == null),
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

  /// True for AO3's adult-content notice page. The page asks a person to
  /// confirm before showing a work; it is not a bookmark list or a missing
  /// work.
  bool isAdultContentNotice(String html) {
    final Document doc = _document(html);
    // A bookmark list often has links with view_adult=true. It is never the
    // notice page itself.
    if (doc.querySelector('li.bookmark, .bookmarks-index') != null) {
      return false;
    }
    final String text = _text(doc.body).toLowerCase();
    if (text.contains('this work could have adult content')) {
      return true;
    }
    final List<Element> adultLinks =
        doc.querySelectorAll('a[href*="view_adult=true"]');
    bool proceedLink = false;
    for (final Element link in adultLinks) {
      final String label = _text(link).toLowerCase();
      if (label.contains('proceed') || label.contains('continue')) {
        proceedLink = true;
        break;
      }
    }
    return proceedLink &&
        text.contains('adult content') &&
        doc.querySelector('.landmark, .caution') != null;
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
      categories: _tagGroup(doc, 'dd.category', TagKind.category),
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
        item.querySelector('.header .heading') ??
        item.querySelector('h4.heading') ??
        item.querySelector('h3.heading');
    final Element? workLink = _firstWorkLink(item, heading);
    final String href = workLink?.attributes['href'] ?? '';
    final String? ao3Id = Ao3Urls.workIdFromUrl(href);
    final String fullUrl = href.isEmpty ? '' : Ao3Urls.absolute(href);
    // An external work links to /external_works/<id> or to a site outside AO3.
    // A series link is not an external bookmark.
    final bool external = ao3Id == null &&
        href.isNotEmpty &&
        (fullUrl.contains('/external_works/') || !Ao3Urls.isAo3Url(fullUrl));
    final Element? user = item.querySelector(
      '.user.module, .user, .bookmarker.module, .bookmarker',
    );

    final String? chapters = _textOrNull(item.querySelector('dd.chapters'));
    final _Chapters? parts = _chapters(chapters);
    final String status = _textOrNull(item.querySelector('dd.status')) ?? '';
    final Element? seriesBlock = _seriesBlockFor(item);
    final Element? userStatus = user?.querySelector('p.status, .status');
    final String userStatusText = _text(userStatus);
    final bool isPrivate = item.classes.contains('private') ||
        item.classes.contains('private-bookmark') ||
        user?.querySelector('.private, [data-private], .private-bookmark') !=
            null ||
        item.querySelector('span.private, .status .private') != null ||
        item.attributes['data-private'] == 'true' ||
        userStatusText.contains('Private Bookmark');
    final bool isRec = item.classes.contains('rec') ||
        user?.querySelector('.rec, [data-rec]') != null ||
        item.querySelector('span.rec, .status .rec') != null ||
        item.attributes['data-rec'] == 'true' ||
        userStatusText.contains('Rec');
    final String title = _titleOf(workLink, heading);
    final String itemText = _text(item).toLowerCase();
    final bool restricted =
        itemText.contains('only available to registered users') ||
            item.classes.contains('restricted') ||
            item
                    .querySelector('.restricted, .message')
                    ?.text
                    .toLowerCase()
                    .contains('only available to registered users') ==
                true;
    final bool deleted = item.classes.contains('deleted') ||
        item.querySelector('.deleted, .deleted-work') != null ||
        _text(heading).toLowerCase().contains('deleted work') ||
        _text(item.querySelector('.header .message'))
            .toLowerCase()
            .contains('has been deleted');

    return ParsedBookmark(
      workUrl: fullUrl,
      ao3Id: ao3Id,
      title: title.isEmpty ? 'Deleted work' : title,
      authors: _bookmarkAuthors(item, user),
      summary: _textOrNull(item.querySelector('.summary .userstuff') ??
          item.querySelector('blockquote.summary') ??
          item.querySelector('.blurb .summary') ??
          item.querySelector('.summary')),
      wordCount: _numberOf(_textOrNull(item.querySelector('dd.words'))),
      chaptersPosted: parts?.posted,
      chaptersTotal: parts?.total,
      workStatusText: status.isEmpty ? null : status,
      // The work's own date is in the header. The bookmark date is a separate
      // line in my bookmark block, so it must never stand in for this one.
      lastUpdated: _parseDateKeepOrder(
        _textOrNull(item.querySelector('.header .datetime')),
      ),
      tags: _bookmarkTags(item, user),
      bookmarkTags: _bookmarkerTags(item, user),
      bookmarkNotes: _bookmarkNotes(item, user),
      bookmarkId: _bookmarkId(item),
      isPrivate: isPrivate,
      isRec: isRec,
      bookmarkCollections: _collections(item, user),
      bookmarkedAt: _bookmarkDate(item, user),
      isExternal: external,
      isRestricted: restricted,
      isDeleted: deleted,
      seriesName: _seriesName(seriesBlock),
      seriesUrl: _seriesUrl(seriesBlock),
      seriesId: _seriesId(seriesBlock),
      seriesPosition: _seriesPosition(seriesBlock),
    );
  }

  /// The bookmark info block that holds my tags, notes and dates.
  Element? _seriesBlockFor(Element item) {
    final Element? direct = item.querySelector('.series');
    if (direct != null) {
      return direct;
    }
    final Element? link = item.querySelector('a[href*="/series/"]');
    if (link == null) {
      return null;
    }
    Element? node = link.parent;
    while (node != null && node != item) {
      final String tag = node.localName ?? '';
      if (tag == 'h6' || tag == 'h5' || tag == 'p' || tag == 'div') {
        return node;
      }
      node = node.parent;
    }
    return link.parent;
  }

  /// Authors on a bookmark blurb. Never takes the bookmarker's account link
  /// or a bookmark-tag link for an author.
  List<ParsedAuthor> _bookmarkAuthors(Element item, Element? user) {
    bool inUser(Element element) {
      if (user == null) {
        return false;
      }
      Element? node = element;
      while (node != null) {
        if (node == user) {
          return true;
        }
        node = node.parent;
      }
      return false;
    }

    final List<Element> links = <Element>[];
    for (final Element link in item.querySelectorAll('a[rel=author]')) {
      if (!inUser(link)) {
        links.add(link);
      }
    }
    if (links.isEmpty) {
      for (final Element link in item.querySelectorAll(
          '.byline a[href*="/users/"], h3.byline a, h5.byline a')) {
        if (!inUser(link)) {
          links.add(link);
        }
      }
    }
    if (links.isEmpty) {
      for (final Element link in item.querySelectorAll(
        '.header .heading a[href*="/users/"], h4.heading a[href*="/users/"]',
      )) {
        final String href = link.attributes['href'] ?? '';
        if (!inUser(link) &&
            !href.contains('tag_id=') &&
            !href.contains('/bookmarks')) {
          links.add(link);
        }
      }
    }
    return _authorsFrom(links);
  }

  DateTime? _bookmarkDate(Element item, Element? user) {
    final Element? own = user?.querySelector('p.datetime, .datetime');
    if (own != null) {
      return _parseDateKeepOrder(_textOrNull(own));
    }
    for (final Element date in item.querySelectorAll('.datetime')) {
      Element? node = date;
      bool inHeader = false;
      while (node != null && node != item) {
        if (node.classes.contains('header')) {
          inHeader = true;
          break;
        }
        node = node.parent;
      }
      if (!inHeader) {
        return _parseDateKeepOrder(_textOrNull(date));
      }
    }
    return null;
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

  /// True when [element] is inside [container].
  bool _inside(Element element, Element? container) {
    if (container == null) {
      return false;
    }
    Element? node = element;
    while (node != null) {
      if (node == container) {
        return true;
      }
      node = node.parent;
    }
    return false;
  }

  /// Work tags on a bookmark blurb, read from the page structure.
  ///
  /// AO3 skins change colors and layout, not these classes, element types and
  /// link patterns. Tags inside my bookmarker block (links with `tag_id=` or
  /// `/users/.../bookmarks`) are never work tags here. Hidden elements (CSS
  /// `display:none`, `hidden`, `<details>`) stay in the DOM and are read.
  List<ParsedTag> _bookmarkTags(Element item, Element? user) {
    final List<ParsedTag> tags = <ParsedTag>[];
    void add(ParsedTag tag) {
      if (tag.name.isNotEmpty &&
          !tags
              .any((ParsedTag t) => t.name == tag.name && t.kind == tag.kind)) {
        tags.add(tag);
      }
    }

    bool bookmarkerLink(Element link) {
      final String href = link.attributes['href'] ?? '';
      return href.contains('tag_id=') ||
          href.contains('/bookmarks') ||
          href.contains('/collections/');
    }

    // Fandoms often sit in their own heading, inside or outside .header.
    final List<Element> fandomBlocks =
        item.querySelectorAll('h5.fandoms, .fandoms');
    for (final Element block in fandomBlocks) {
      if (_inside(block, user)) {
        continue;
      }
      for (final Element link in block.querySelectorAll('a')) {
        if (!bookmarkerLink(link)) {
          add(ParsedTag(_text(link), TagKind.fandom));
        }
      }
    }
    // The rest of the work's tags are lists with known AO3 tag classes.
    final Set<Element> lists = <Element>{
      ...item.querySelectorAll('ul.tags, ol.tags, .tag-list'),
    };
    for (final Element list in lists) {
      if (_inside(list, user)) {
        continue;
      }
      if (bookmarkerLink(list)) {
        continue;
      }
      // A list whose links point at bookmark tags belongs to me, not the work.
      final Element? firstLink = list.querySelector('a');
      if (firstLink != null && bookmarkerLink(firstLink)) {
        continue;
      }
      for (final Element entry in list.querySelectorAll('li')) {
        final TagKind? kind = _kindOf(entry.classes);
        if (kind == null) {
          continue;
        }
        final List<Element> links = entry.querySelectorAll('a');
        if (links.isEmpty) {
          final String name = _text(entry);
          if (name.isNotEmpty) {
            add(ParsedTag(name, kind));
          }
        } else {
          for (final Element link in links) {
            add(ParsedTag(_text(link), kind));
          }
        }
      }
    }
    return tags;
  }

  /// My bookmark tags, kept apart from the work's tags.
  ///
  /// The bookmarker block may use `ul.tags`, `.meta.tags`, `ul.commas` or another
  /// wrapper, and a skin may hide it. The links to `/bookmarks?tag_id=` are the
  /// reliable structure, with the tag lists inside the bookmarker block as a
  /// second source. Collections are never bookmark tags.
  List<String> _bookmarkerTags(Element item, Element? user) {
    final List<String> names = <String>[];
    final Set<String> seen = <String>{};
    void add(Element link) {
      final String href = link.attributes['href'] ?? '';
      if (href.contains('/collections/') || href.contains('/works/')) {
        return;
      }
      final String name = _text(link);
      if (name.isNotEmpty && seen.add(name.toLowerCase())) {
        names.add(name);
      }
    }

    // First: bookmark-tag links in the bookmarker block. This covers layouts
    // where the list has no `tags` class or is outside the usual block.
    final Element scope = user ?? item;
    for (final Element link in scope.querySelectorAll('a[href*="tag_id="]')) {
      add(link);
    }
    if (user != null) {
      for (final Element block
          in user.querySelectorAll('ul.tags, ol.tags, .tags')) {
        for (final Element link in block.querySelectorAll('a')) {
          final String href = link.attributes['href'] ?? '';
          // Skip collection, work and account links.
          if (href.contains('/collections/') ||
              href.contains('/works/') ||
              href.contains('/users/logout')) {
            continue;
          }
          add(link);
        }
      }
    }
    // A tag list may be outside a recognised .user wrapper. Links with
    // tag_id are unambiguous and safe to collect anywhere in the blurb.
    for (final Element link in item.querySelectorAll('a[href*="tag_id="]')) {
      add(link);
    }
    return names;
  }

  /// Notes I wrote on the bookmark, kept apart from the work summary.
  String? _bookmarkNotes(Element item, Element? user) {
    final Element? own = user?.querySelector(
      'blockquote.userstuff.notes, .userstuff.notes, blockquote.userstuff, .notes .userstuff, .notes',
    );
    if (own != null) {
      return _notesText(own);
    }
    for (final Element block in item.querySelectorAll(
        'blockquote.userstuff.notes, .userstuff.notes, blockquote.notes, .notes .userstuff')) {
      if (_inside(block, user)) {
        continue;
      }
      // Never take the work summary for my note.
      if (block.classes.contains('summary') ||
          (block.parent?.classes.contains('summary') ?? false)) {
        continue;
      }
      return _notesText(block);
    }
    return null;
  }

  /// The real bookmark list on the page, including layouts that put the
  /// blurb class before the bookmark class or use the bookmark id alone.
  List<Element> _bookmarkItems(Document doc) {
    final List<Element> items = <Element>[];
    void add(Element element) {
      if (element.localName != 'li') {
        return;
      }
      if (!items.contains(element)) {
        items.add(element);
      }
    }

    for (final Element element in doc.querySelectorAll('li.bookmark')) {
      add(element);
    }
    if (items.isEmpty) {
      for (final Element element in doc.querySelectorAll(
          '.bookmarks-index .bookmark, li[id^="bookmark_"]')) {
        add(element);
      }
    }
    return items;
  }

  bool _hasBookmarkList(Document doc) =>
      doc.querySelector('ol.bookmark, .bookmarks-index ol, .bookmark.index') !=
      null;

  /// True when AO3 clearly shows an empty bookmark list, not a broken page.
  bool _saysEmpty(Document doc, String text, int? totalBookmarks) {
    if (totalBookmarks == 0) {
      return true;
    }
    final String lower = text.toLowerCase();
    if (doc.querySelector('.bookmarks-index') != null &&
        (lower.contains('no bookmarks') ||
            lower.contains("don't have any bookmarks") ||
            lower.contains('0 bookmarks'))) {
      return true;
    }
    final bool hasBookmarkListElement =
        doc.querySelector('ol.bookmark, .bookmarks-index ol.bookmark') != null;
    final bool noPromisedItems = totalBookmarks == null &&
        doc.querySelector(
                '.bookmarks-index .pagination, .bookmarks-index ol.pagy, .bookmarks-index nav.pagination') ==
            null;
    return hasBookmarkListElement && noPromisedItems;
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

  String? _collections(Element item, Element? user) {
    // Use the links to /collections/, not a label's visible words. A hidden
    // list is still in the DOM and is read the same way.
    final Element scope = user ?? item;
    final List<String> names = <String>[];
    final Set<String> seen = <String>{};
    for (final Element link
        in scope.querySelectorAll('a[href*="/collections/"]')) {
      final String name = _text(link);
      if (name.isNotEmpty && seen.add(name.toLowerCase())) {
        names.add(name);
      }
    }
    if (names.isEmpty && user != null) {
      for (final Element link
          in item.querySelectorAll('a[href*="/collections/"]')) {
        final String name = _text(link);
        if (name.isNotEmpty && seen.add(name.toLowerCase())) {
          names.add(name);
        }
      }
    }
    if (names.isNotEmpty) {
      return names.join(', ');
    }
    // Fallback for a plain collections line with no links.
    final Element? line = scope.querySelector('.collections');
    if (line != null) {
      final String cleaned =
          _text(line).replaceFirst(RegExp('^Collections?:?\\s*'), '');
      return cleaned.isEmpty ? null : cleaned;
    }
    return null;
  }

  String? _bookmarkId(Element item) {
    for (final String key in <String>['id', 'data-bookmark-id']) {
      final String? id = item.attributes[key];
      if (id == null) {
        continue;
      }
      final RegExpMatch? match = _digits.firstMatch(id);
      if (match != null) {
        return match.group(0);
      }
    }
    return null;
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
    final Set<Element> pagers = <Element>{
      ...doc.querySelectorAll(
        '.pagination, ol.pagy, nav.pagination, [aria-label="pagination"], '
        '[aria-label="Pagination"]',
      ),
    };
    if (pagers.isEmpty) {
      // Some skins or saved pages keep only the numbered pager list.
      for (final Element link
          in doc.querySelectorAll('a[rel="next"], a[rel="prev"]')) {
        Element? node = link.parent;
        while (node != null && node != doc.documentElement) {
          if (node.localName == 'ol' ||
              node.localName == 'ul' ||
              node.localName == 'nav') {
            pagers.add(node);
            break;
          }
          node = node.parent;
        }
      }
    }
    if (pagers.isEmpty) {
      return null;
    }
    int highest = page;
    bool found = false;
    for (final Element pager in pagers) {
      for (final Element link in pager.querySelectorAll('a, span')) {
        final String text = _text(link);
        final int? number = int.tryParse(text);
        if (number != null && number > highest) {
          highest = number;
          found = true;
        }
        final String href = link.attributes['href'] ?? '';
        final Uri? uri = Uri.tryParse(Ao3Urls.absolute(href));
        final int? fromQuery = int.tryParse(uri?.queryParameters['page'] ?? '');
        if (fromQuery != null && fromQuery > highest) {
          highest = fromQuery;
          found = true;
        }
      }
    }
    return found || highest > page
        ? highest
        : (highest >= page ? highest : null);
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
    if (classes.contains('categories') || classes.contains('category')) {
      return TagKind.category;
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
