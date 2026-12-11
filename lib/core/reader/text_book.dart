/// Reading HTML, TXT and DOCX files.
///
/// Each one becomes the same chapters and paragraphs as the other formats, so
/// the reader looks and works the same whatever the file type. Files are only
/// read, never changed.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../models/enums.dart';
import 'book.dart';
import 'html_blocks.dart';

class TextBook {
  const TextBook._();

  // ------------------------------------------------------------------- HTML

  /// One downloadable HTML page. AO3 puts each chapter under its own heading.
  static BookDocument readHtml(
    Uint8List bytes, {
    String? filePath,
    String? name,
  }) {
    final String html = _decodeText(bytes);
    final Document doc = html_parser.parse(html);
    final List<BookBlock> blocks = HtmlBlocks.fromBody(doc.body);
    if (blocks.isEmpty) {
      throw const BookOpenException(
        'This HTML file holds no readable text.',
        suggestion: 'Try the EPUB or TXT file from AO3.',
      );
    }
    final String? title = HtmlBlocks.firstHeading(html) ?? _plain(name);
    final List<BookChapter> chapters = HtmlBlocks.chaptersFrom(
      blocks,
      fallbackTitle: title ?? 'Story',
      sourceName: name,
    );
    return BookDocument(
      title: title ?? 'Untitled story',
      chapters: chapters,
      format: DownloadFormat.html,
      filePath: filePath,
    );
  }

  // -------------------------------------------------------------------- TXT

  static final RegExp _chapterStart = RegExp(
    r'^\s*(chapter\s+(?:[0-9]+|[ivxlc]+|one|two|three|four|five|six|seven|eight|nine|ten|'
    r'eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty)\b.*|'
    r'prologue\b.*|epilogue\b.*|part\s+(?:[0-9]+|[ivxlc]+)\b.*)\s*$',
    caseSensitive: false,
    multiLine: true,
  );

  /// A plain text file. Chapter headings such as "Chapter 3" start a chapter.
  static BookDocument readTxt(
    Uint8List bytes, {
    String? filePath,
    String? name,
  }) {
    final String text =
        _decodeText(bytes).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (text.trim().isEmpty) {
      throw const BookOpenException(
        'This text file is empty.',
        suggestion: 'Download the work again from AO3.',
      );
    }
    final List<BookChapter> chapters = <BookChapter>[];
    String title = _plain(name) ?? 'Story';

    final List<RegExpMatch> starts = _chapterStart.allMatches(text).toList();
    if (starts.length >= 2) {
      final String before = text.substring(0, starts.first.start).trim();
      if (before.isNotEmpty) {
        chapters.add(BookChapter(
          title: 'Beginning',
          blocks: _paragraphs(before),
        ));
      }
      for (int i = 0; i < starts.length; i++) {
        final int from = starts[i].start;
        final int to =
            i + 1 < starts.length ? starts[i + 1].start : text.length;
        final String heading = starts[i].group(0)!.trim();
        final String body =
            text.substring(from + starts[i].group(0)!.length, to).trim();
        chapters.add(BookChapter(
          title: heading,
          blocks: <BookBlock>[
            BookBlock(
              runs: <BookRun>[BookRun(heading, bold: true)],
              style: BookBlockStyle.heading2,
            ),
            ..._paragraphs(body),
          ],
        ));
      }
      if (chapters.isNotEmpty) {
        title = chapters.length > 1 ? title : chapters.first.title;
      }
    } else {
      chapters.add(BookChapter(title: title, blocks: _paragraphs(text)));
    }

    if (chapters.isEmpty) {
      throw const BookOpenException(
        'This text file holds no readable text.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }
    return BookDocument(
      title: title,
      chapters: chapters,
      format: DownloadFormat.txt,
      filePath: filePath,
    );
  }

  /// Text to paragraphs: one blank line between paragraphs.
  static List<BookBlock> _paragraphs(String text) {
    final List<BookBlock> blocks = <BookBlock>[];
    for (final String part in text.split(RegExp(r'\n\s*\n'))) {
      final String trimmed = part.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      final String squashed = trimmed.replaceAll(RegExp(r'\s*\n\s*'), ' ');
      blocks.add(BookBlock(runs: <BookRun>[BookRun(squashed)]));
    }
    return blocks;
  }

  // ------------------------------------------------------------------- DOCX

  /// A Word file is a ZIP with one XML page inside.
  static BookDocument readDocx(
    Uint8List bytes, {
    String? filePath,
    String? name,
  }) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const BookOpenException(
        'This Word file could not be opened. The file may be damaged.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }
    ArchiveFile? page;
    for (final ArchiveFile file in archive.files) {
      final String lower = file.name.toLowerCase();
      if (lower == 'word/document.xml' || lower == 'word/document2.xml') {
        page = file;
        break;
      }
    }
    if (page == null) {
      throw const BookOpenException(
        'This Word file has no text page inside it.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }
    final Object? content = page.content;
    if (content is! List<int>) {
      throw const BookOpenException(
        'This Word file could not be read.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }
    final String xml = utf8.decode(content, allowMalformed: true);
    final Document doc = html_parser.parse(xml);

    final List<BookBlock> blocks = <BookBlock>[];
    for (final Element paragraph in doc.querySelectorAll('w\\:p, p')) {
      final StringBuffer text = StringBuffer();
      for (final Element piece in paragraph.querySelectorAll('w\\:t, t')) {
        text.write(piece.text);
      }
      final String line =
          text.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.isEmpty) {
        continue;
      }
      final String styleName =
          (paragraph.querySelector('w\\:pstyle, pstyle')?.attributes['w:val'] ??
                  '')
              .toLowerCase();
      final BookBlockStyle style = styleName.contains('heading')
          ? BookBlockStyle.heading2
          : BookBlockStyle.body;
      blocks.add(BookBlock(
        runs: <BookRun>[BookRun(line, bold: style != BookBlockStyle.body)],
        style: style,
      ));
    }

    if (blocks.isEmpty) {
      throw const BookOpenException(
        'This Word file holds no readable text. Pictures cannot be read here.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }
    final String? title = _plain(name);
    return BookDocument(
      title: title ?? 'Untitled story',
      chapters: HtmlBlocks.chaptersFrom(
        blocks,
        fallbackTitle: title ?? 'Story',
        sourceName: name,
      ),
      format: DownloadFormat.docx,
      filePath: filePath,
    );
  }

  // ---------------------------------------------------------------- helpers

  /// Text with the right letters for the file: UTF-8 if it works, else Latin-1.
  static String _decodeText(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes, allowInvalid: true);
    }
  }

  static String? _plain(String? name) {
    if (name == null || name.trim().isEmpty) {
      return null;
    }
    final String base = name
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return base.isEmpty ? null : base;
  }
}
