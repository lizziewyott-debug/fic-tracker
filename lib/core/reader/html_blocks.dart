/// Turns HTML or XHTML into the paragraphs the reader shows.
///
/// Safety, straight from MASTER_PROMPT.md: scripts are blocked. This code never
/// renders a file's own markup and never runs a browser, so a script, an
/// embedded page, a style or a remote image cannot do anything at all. Only the
/// text and the simple emphasis survive.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'book.dart';

/// Tags whose content is dropped whole.
const Set<String> _dropped = <String>{
  'script',
  'style',
  'noscript',
  'iframe',
  'frame',
  'frameset',
  'object',
  'embed',
  'applet',
  'svg',
  'math',
  'canvas',
  'video',
  'audio',
  'form',
  'input',
  'button',
  'select',
  'textarea',
  'template',
  'link',
  'meta',
};

const Set<String> _headings = <String>{'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

/// Tags that start a new paragraph.
const Set<String> _block = <String>{
  'p',
  'div',
  'section',
  'article',
  'main',
  'header',
  'footer',
  'aside',
  'blockquote',
  'li',
  'ul',
  'ol',
  'dl',
  'dt',
  'dd',
  'table',
  'thead',
  'tbody',
  'tr',
  'td',
  'th',
  'figure',
  'figcaption',
  'center',
  'address',
};

/// Tags that carry no text but start a new paragraph.
const Set<String> _breaks = <String>{'br'};

class HtmlBlocks {
  const HtmlBlocks._();

  /// Reads a whole HTML page and gives its paragraphs.
  static List<BookBlock> parse(String html) {
    final Document doc = html_parser.parse(html);
    return fromBody(doc.body);
  }

  /// Reads one part of a page, for example one file inside an EPUB.
  static List<BookBlock> fromBody(Element? body) {
    if (body == null) {
      return const <BookBlock>[];
    }
    final _Builder builder = _Builder();
    builder.visit(body, italic: false, bold: false, style: BookBlockStyle.body);
    builder.flush(BookBlockStyle.body);
    return builder.blocks;
  }

  /// The first heading's text, used as the chapter title.
  static String? firstHeading(String html) {
    final Document doc = html_parser.parse(html);
    for (final String tag in <String>['h1', 'h2', 'h3']) {
      final Element? element = doc.querySelector(tag);
      if (element != null) {
        final String text = _squash(element.text);
        if (text.isNotEmpty) {
          return text;
        }
      }
    }
    final Element? title = doc.querySelector('title');
    final String text = title == null ? '' : _squash(title.text);
    return text.isEmpty ? null : text;
  }

  /// Splits a long page into chapters at its biggest headings.
  ///
  /// AO3's own HTML download has one heading per chapter. A page with no
  /// headings stays one chapter.
  static List<BookChapter> chaptersFrom(
    List<BookBlock> blocks, {
    required String fallbackTitle,
    String? sourceName,
  }) {
    final List<BookChapter> chapters = <BookChapter>[];
    String title = fallbackTitle;
    List<BookBlock> current = <BookBlock>[];

    void save() {
      if (current.any((BookBlock block) => !block.isEmpty)) {
        chapters.add(BookChapter(
          title: title.trim().isEmpty ? fallbackTitle : title.trim(),
          blocks: List<BookBlock>.unmodifiable(current),
          sourceName: sourceName,
        ));
      }
      current = <BookBlock>[];
    }

    for (final BookBlock block in blocks) {
      final bool startsChapter = (block.style == BookBlockStyle.heading2 ||
              block.style == BookBlockStyle.heading1) &&
          current.any((BookBlock b) => !b.isEmpty) &&
          block.wordCount <= 20;
      if (startsChapter) {
        // A page that begins with the work's own title puts the first chapter
        // heading right under it. That heading names the first chapter; it does
        // not make a chapter of the title alone.
        final bool onlyTheTitle = current.length == 1 &&
            current.first.style == BookBlockStyle.heading1;
        if (onlyTheTitle) {
          current.clear();
          title = block.text;
        } else {
          save();
          title = block.text;
        }
      }
      current.add(block);
    }
    save();
    if (chapters.isEmpty) {
      chapters.add(BookChapter(
        title: fallbackTitle,
        blocks: blocks,
        sourceName: sourceName,
      ));
    }
    return chapters;
  }

  static String _squash(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Builds paragraphs while walking the tree once.
class _Builder {
  final List<BookBlock> blocks = <BookBlock>[];
  final List<BookRun> _runs = <BookRun>[];

  void visit(
    Node node, {
    required bool italic,
    required bool bold,
    required BookBlockStyle style,
  }) {
    if (node is Text) {
      _addText(node.text, italic, bold);
      return;
    }
    if (node is! Element) {
      return;
    }
    final String tag = (node.localName ?? '').toLowerCase();
    if (_dropped.contains(tag)) {
      return;
    }
    if (_breaks.contains(tag)) {
      _addText('\n', italic, bold);
      return;
    }
    if (tag == 'hr') {
      flush(style);
      blocks.add(const BookBlock(
        runs: <BookRun>[BookRun('')],
        style: BookBlockStyle.divider,
      ));
      return;
    }
    if (tag == 'img') {
      final String alt = (node.attributes['alt'] ?? '').trim();
      if (alt.isNotEmpty) {
        _addText('[$alt]', italic, bold);
      }
      return;
    }
    if (_headings.contains(tag)) {
      flush(style);
      final String text = _squash(node.text);
      if (text.isNotEmpty) {
        blocks.add(BookBlock(
          runs: <BookRun>[BookRun(text, bold: true)],
          style: tag == 'h1' || tag == 'h2'
              ? BookBlockStyle.heading1
              : BookBlockStyle.heading2,
        ));
      }
      return;
    }
    if (tag == 'pre') {
      flush(style);
      blocks.add(BookBlock(
        runs: <BookRun>[BookRun(node.text)],
        style: BookBlockStyle.preformatted,
      ));
      return;
    }
    if (tag == 'blockquote') {
      flush(style);
      final _Builder inner = _Builder();
      for (final Node child in node.nodes) {
        inner.visit(child,
            italic: italic, bold: bold, style: BookBlockStyle.quote);
      }
      inner.flush(BookBlockStyle.quote);
      blocks.addAll(inner.blocks);
      return;
    }
    if (tag == 'li') {
      flush(style);
      final _Builder inner = _Builder();
      for (final Node child in node.nodes) {
        inner.visit(child,
            italic: italic, bold: bold, style: BookBlockStyle.listItem);
      }
      inner.flush(BookBlockStyle.listItem);
      for (final BookBlock block in inner.blocks) {
        if (block.style == BookBlockStyle.divider) {
          continue;
        }
        blocks.add(BookBlock(
          runs: <BookRun>[
            const BookRun('• '),
            ...block.runs,
          ],
          style: BookBlockStyle.listItem,
        ));
      }
      return;
    }
    if (_block.contains(tag)) {
      flush(style);
      for (final Node child in node.nodes) {
        visit(child, italic: italic, bold: bold, style: style);
      }
      flush(style);
      return;
    }

    final bool nextItalic = italic || tag == 'em' || tag == 'i';
    final bool nextBold = bold || tag == 'strong' || tag == 'b';
    for (final Node child in node.nodes) {
      visit(
        child,
        italic: nextItalic,
        bold: nextBold,
        style: style,
      );
    }
  }

  void _addText(String text, bool italic, bool bold) {
    if (text.isEmpty) {
      return;
    }
    final String clean = text.replaceAll(RegExp(r'[ \t\r\n]+'), ' ');
    if (clean.isEmpty) {
      return;
    }
    final BookRun? last = _runs.isEmpty ? null : _runs.last;
    if (last != null && last.italic == italic && last.bold == bold) {
      _runs[_runs.length - 1] =
          BookRun('${last.text}$clean', italic: italic, bold: bold);
      return;
    }
    _runs.add(BookRun(clean, italic: italic, bold: bold));
  }

  /// Ends the paragraph being built.
  void flush(BookBlockStyle style) {
    if (_runs.isEmpty) {
      return;
    }
    final List<BookRun> runs = _trimmed();
    _runs.clear();
    if (runs.isEmpty) {
      return;
    }
    blocks.add(BookBlock(runs: runs, style: style));
  }

  List<BookRun> _trimmed() {
    final List<BookRun> runs = List<BookRun>.of(_runs);
    while (runs.isNotEmpty) {
      final String text = runs.first.text.replaceFirst(RegExp(r'^[ \n]+'), '');
      if (text.isEmpty) {
        runs.removeAt(0);
      } else {
        runs[0] =
            BookRun(text, italic: runs.first.italic, bold: runs.first.bold);
        break;
      }
    }
    while (runs.isNotEmpty) {
      final String text = runs.last.text.replaceFirst(RegExp(r'[ \n]+$'), '');
      if (text.isEmpty) {
        runs.removeLast();
      } else {
        runs[runs.length - 1] =
            BookRun(text, italic: runs.last.italic, bold: runs.last.bold);
        break;
      }
    }
    return runs;
  }

  static String _squash(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();
}
