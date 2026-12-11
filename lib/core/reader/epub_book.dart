/// Reading EPUB files with the text the reader can show.
///
/// An EPUB is a ZIP file with a list of pages in reading order. This reads that
/// list and turns each page into paragraphs. The file itself is only read, never
/// written, and nothing inside it is allowed to run.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/enums.dart';
import 'book.dart';
import 'html_blocks.dart';

class EpubBook {
  const EpubBook._();

  static final RegExp _rootFile =
      RegExp(r'<rootfile[^>]*full-path\s*=\s*"([^"]+)"', caseSensitive: false);
  static final RegExp _item = RegExp(r'<item\b[^>]*>', caseSensitive: false);
  static final RegExp _itemRef =
      RegExp(r'<itemref\b[^>]*idref\s*=\s*"([^"]+)"', caseSensitive: false);
  static final RegExp _tagTitle = RegExp(r'<dc:title[^>]*>(.*?)</dc:title>',
      caseSensitive: false, dotAll: true);
  static final RegExp _tagCreator = RegExp(
      r'<dc:creator[^>]*>(.*?)</dc:creator>',
      caseSensitive: false,
      dotAll: true);
  static final RegExp _attribute = RegExp(r'([a-zA-Z:-]+)\s*=\s*"([^"]*)"');

  /// Reads an EPUB file.
  static BookDocument read(Uint8List bytes, {String? filePath, String? name}) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const BookOpenException(
        'This EPUB could not be opened. The file may be damaged or only part '
        'of it was saved.',
        suggestion: 'Download it again, or try the HTML or TXT file instead.',
      );
    }
    final Map<String, ArchiveFile> files = <String, ArchiveFile>{};
    for (final ArchiveFile file in archive.files) {
      if (file.isFile) {
        files[file.name.replaceAll('\\', '/')] = file;
      }
    }

    final String? container = _textOf(
        files['META-INF/container.xml'] ?? files['meta-inf/container.xml']);
    String opfPath = '';
    if (container != null) {
      opfPath = _rootFile.firstMatch(container)?.group(1) ?? '';
    }
    opfPath = _cleanPath(opfPath);
    if (opfPath.isEmpty || !files.containsKey(opfPath)) {
      // Some writers leave out container.xml. Use the first .opf in the file.
      for (final String name in files.keys) {
        if (name.toLowerCase().endsWith('.opf')) {
          opfPath = name;
          break;
        }
      }
    }
    if (opfPath.isEmpty) {
      throw const BookOpenException(
        'This EPUB has no list of pages inside it, so the reader cannot find '
        'the story.',
        suggestion: 'Try another file type from AO3, such as HTML.',
      );
    }

    final String opf = _textOf(files[opfPath]) ?? '';
    final String directory = _directoryOf(opfPath);
    final Map<String, String> manifest = <String, String>{};
    final Map<String, String> types = <String, String>{};
    for (final RegExpMatch match in _item.allMatches(opf)) {
      final Map<String, String> attributes = <String, String>{};
      for (final RegExpMatch pair in _attribute.allMatches(match.group(0)!)) {
        attributes[pair.group(1)!.toLowerCase()] = pair.group(2)!;
      }
      final String? id = attributes['id'];
      final String? href = attributes['href'];
      if (id == null || href == null) {
        continue;
      }
      manifest[id] = _cleanPath(_join(directory, href));
      types[id] = (attributes['media-type'] ?? '').toLowerCase();
    }

    final List<String> order = <String>[];
    for (final RegExpMatch match in _itemRef.allMatches(opf)) {
      final String? path = manifest[match.group(1)];
      if (path != null && !order.contains(path)) {
        order.add(path);
      }
    }
    if (order.isEmpty) {
      // No spine: read every page in the file, in name order.
      final List<String> pages = manifest.values
          .where((String path) => _looksLikePage(path))
          .toList()
        ..sort();
      order.addAll(pages);
    }

    final String title =
        _plain(_firstGroup(_tagTitle, opf)) ?? _plain(name) ?? 'Untitled story';
    final String? author = _plain(_firstGroup(_tagCreator, opf));

    final List<BookChapter> chapters = <BookChapter>[];
    int number = 0;
    for (final String path in order) {
      final ArchiveFile? file = files[path];
      if (file == null) {
        continue;
      }
      final String? html = _textOf(file);
      if (html == null || html.trim().isEmpty) {
        continue;
      }
      number++;
      final List<BookBlock> blocks = HtmlBlocks.parse(html);
      if (blocks.every((BookBlock block) => block.isEmpty)) {
        continue;
      }
      final String? heading = HtmlBlocks.firstHeading(html);
      chapters.add(BookChapter(
        title: heading ?? 'Part $number',
        blocks: blocks,
        sourceName: path,
      ));
    }

    if (chapters.isEmpty) {
      throw const BookOpenException(
        'This EPUB opened, but it holds no readable text. It may only have '
        'pictures in it.',
        suggestion: 'Try the HTML file from AO3 instead.',
      );
    }

    return BookDocument(
      title: title,
      author: author,
      chapters: chapters,
      format: DownloadFormat.epub,
      filePath: filePath,
    );
  }

  static bool _looksLikePage(String path) {
    final String lower = path.toLowerCase();
    return lower.endsWith('.xhtml') ||
        lower.endsWith('.html') ||
        lower.endsWith('.htm');
  }

  static String? _textOf(ArchiveFile? file) {
    if (file == null) {
      return null;
    }
    final Object? content = file.content;
    if (content is! List<int>) {
      return null;
    }
    return utf8.decode(content, allowMalformed: true);
  }

  static String? _firstGroup(RegExp pattern, String text) {
    final RegExpMatch? match = pattern.firstMatch(text);
    return match?.group(1);
  }

  /// Removes markup from a small value such as a title.
  static String? _plain(String? value) {
    if (value == null) {
      return null;
    }
    final String text = value
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }

  static String _cleanPath(String path) {
    String clean = Uri.decodeFull(path.trim()).replaceAll('\\', '/');
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    if (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    return clean;
  }

  static String _directoryOf(String path) {
    final int slash = path.lastIndexOf('/');
    return slash < 0 ? '' : path.substring(0, slash + 1);
  }

  static String _join(String directory, String href) {
    final String clean = href.split('#').first.trim();
    if (clean.startsWith('/')) {
      return clean.substring(1);
    }
    return '$directory$clean';
  }
}
