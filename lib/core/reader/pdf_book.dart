/// Reading the text of PDF files.
///
/// A PDF draws letters on a page rather than storing them as a story, so the app
/// takes the text out and shows it with the reader's own fonts, search and
/// marks. That keeps everything else working: highlights, quotes, the reading
/// ruler and your reading speed.
///
/// Limits, said plainly: pictures are not shown, and the page is not laid out
/// exactly as the PDF lays it out. The reader says so when it opens a PDF, and
/// offers the EPUB file, which is the nicer copy of the same story.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/enums.dart';
import 'book.dart';

class PdfBook {
  const PdfBook._();

  static BookDocument read(
    Uint8List bytes, {
    String? filePath,
    String? name,
  }) {
    if (bytes.length < 5 ||
        ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
      throw const BookOpenException(
        'This file is not a PDF, even though its name says it is.',
        suggestion: 'Check the file in the download list.',
      );
    }

    final String raw = latin1.decode(bytes, allowInvalid: true);
    final List<String> lines = <String>[];

    int from = 0;
    int streams = 0;
    while (true) {
      final int start = raw.indexOf('stream', from);
      if (start < 0) {
        break;
      }
      final int afterMark = start + 6;
      int dataStart = afterMark;
      if (dataStart < raw.length && raw[dataStart] == '\r') {
        dataStart++;
      }
      if (dataStart < raw.length && raw[dataStart] == '\n') {
        dataStart++;
      }
      final int end = raw.indexOf('endstream', dataStart);
      if (end < 0) {
        break;
      }
      int dataEnd = end;
      if (dataEnd > dataStart && raw[dataEnd - 1] == '\n') {
        dataEnd--;
      }
      if (dataEnd > dataStart && raw[dataEnd - 1] == '\r') {
        dataEnd--;
      }
      from = end + 9;
      streams++;
      if (dataEnd <= dataStart) {
        continue;
      }
      final Uint8List data = Uint8List.sublistView(bytes, dataStart, dataEnd);
      final Uint8List? plain = _unwrap(data);
      if (plain == null) {
        continue;
      }
      final String content = latin1.decode(plain, allowInvalid: true);
      if (!_looksLikeText(content)) {
        // A picture, a font or the PDF's own index: nothing to read here.
        continue;
      }
      final List<String> found = _textLines(content);
      if (found.isNotEmpty) {
        lines.add('');
        lines.addAll(found);
      }
    }

    if (streams == 0) {
      throw const BookOpenException(
        'This PDF has no pages the app can read.',
        suggestion: 'Try the EPUB file from AO3.',
      );
    }

    final List<BookChapter> chapters = <BookChapter>[];
    final List<String> page = <String>[];
    int pageNumber = 0;
    void savePage() {
      final List<BookBlock> blocks = _paragraphs(page);
      if (blocks.isNotEmpty) {
        pageNumber++;
        chapters.add(BookChapter(title: 'Page $pageNumber', blocks: blocks));
      }
      page.clear();
    }

    for (final String line in lines) {
      if (line.isEmpty) {
        savePage();
      } else {
        page.add(line);
      }
    }
    savePage();

    if (chapters.isEmpty) {
      throw const BookOpenException(
        'This PDF holds no readable text. It may be a scan of paper pages, '
        'which is a picture of words rather than words.',
        suggestion: 'Try the EPUB file from AO3 for this work.',
      );
    }
    final String title = _plain(name) ?? 'Untitled story';
    return BookDocument(
      title: title,
      chapters: chapters,
      format: DownloadFormat.pdf,
      filePath: filePath,
      note: 'PDF: the text is shown. Pictures and the exact page layout are '
          'not shown.',
    );
  }

  /// True for a page's own instructions, which always put text between BT and
  /// ET. A font or a picture has no such pair.
  static bool _looksLikeText(String content) {
    final int start = content.indexOf('BT');
    return start >= 0 && content.indexOf('ET', start) > start;
  }

  /// Undoes the compression a PDF uses for most of its parts.
  static Uint8List? _unwrap(Uint8List data) {
    if (data.length > 2 && data[0] == 0x78) {
      try {
        final List<int> plain = const ZLibDecoder().decodeBytes(data);
        if (plain.isNotEmpty) {
          return Uint8List.fromList(plain);
        }
      } on Object {
        // Not compressed, or compressed in a way this cannot undo.
      }
    }
    return data;
  }

  /// Pulls the shown text out of one page's instructions.
  static List<String> _textLines(String content) {
    final List<String> lines = <String>[];
    final StringBuffer line = StringBuffer();
    final List<double> numbers = <double>[];
    bool sawText = false;

    void flush() {
      final String text =
          line.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      line.clear();
      if (text.isEmpty) {
        return;
      }
      lines.add(text);
    }

    int i = 0;
    while (i < content.length) {
      final int code = content.codeUnitAt(i);
      final String char = content[i];

      if (char == '(') {
        final _StringRead read = _readLiteral(content, i);
        if (read.text.isNotEmpty) {
          line.write(read.text);
          sawText = true;
        }
        i = read.next;
        continue;
      }
      if (char == '<' && i + 1 < content.length && content[i + 1] != '<') {
        final _StringRead read = _readHex(content, i);
        if (read.text.isNotEmpty) {
          line.write(read.text);
          sawText = true;
        }
        i = read.next;
        continue;
      }
      if (char == '<' ||
          char == '>' ||
          char == '[' ||
          char == ']' ||
          char == '/' ||
          char == '%') {
        i++;
        continue;
      }
      if (code == 0x20 || code == 0x0A || code == 0x0D || code == 0x09) {
        i++;
        continue;
      }
      if ((code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          char == "'" ||
          char == '"') {
        final int start = i;
        while (i < content.length &&
            RegExp(r'[A-Za-z\x27"]').hasMatch(content[i])) {
          i++;
        }
        final String word = content.substring(start, i);
        switch (word) {
          case 'Td':
          case 'TD':
            // A move down the page starts a new line. A move along the same
            // line keeps the words together.
            if (numbers.length >= 2 &&
                numbers[numbers.length - 1].abs() > 0.1) {
              flush();
            }
          case 'T*':
            flush();
          case 'ET':
          case 'BT':
            flush();
          case 'Do':
            // A picture: nothing to show here.
            break;
        }
        numbers.clear();
        continue;
      }
      if ((code >= 0x30 && code <= 0x39) ||
          char == '-' ||
          char == '+' ||
          char == '.') {
        final int start = i;
        i++;
        while (
            i < content.length && RegExp(r'[0-9.+\-eE]').hasMatch(content[i])) {
          i++;
        }
        final double? value = double.tryParse(content.substring(start, i));
        if (value != null) {
          // In a text array a big backward step is a word space.
          if (value <= -120 && sawText) {
            line.write(' ');
          }
          numbers.add(value);
          if (numbers.length > 4) {
            numbers.removeAt(0);
          }
        }
        continue;
      }
      i++;
    }
    flush();
    return lines;
  }

  /// A string in brackets, with its escapes undone.
  static _StringRead _readLiteral(String content, int start) {
    final StringBuffer out = StringBuffer();
    int i = start + 1;
    int depth = 1;
    while (i < content.length) {
      final String char = content[i];
      if (char == '\\') {
        i++;
        if (i >= content.length) {
          break;
        }
        final String nextChar = content[i];
        switch (nextChar) {
          case 'n':
            out.write('\n');
          case 'r':
            out.write('\n');
          case 't':
            out.write(' ');
          case 'b':
          case 'f':
            break;
          case '(':
          case ')':
          case '\\':
            out.write(nextChar);
          default:
            if (RegExp(r'[0-7]').hasMatch(nextChar)) {
              final int end = i + 3 <= content.length ? i + 3 : content.length;
              final String digits = content.substring(i, end);
              final int value = int.tryParse(digits, radix: 8) ?? 0;
              out.writeCharCode(value);
              i = end;
              continue;
            }
            out.write(nextChar);
        }
        i++;
        continue;
      }
      if (char == '(') {
        depth++;
      } else if (char == ')') {
        depth--;
        if (depth == 0) {
          i++;
          break;
        }
      }
      out.write(char);
      i++;
    }
    return _StringRead(out.toString(), i);
  }

  /// A string in angle brackets, written as hex.
  static _StringRead _readHex(String content, int start) {
    int end = content.indexOf('>', start + 1);
    if (end < 0) {
      end = content.length;
    }
    String hex = content
        .substring(start + 1, end)
        .replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.length.isOdd) {
      hex = '${hex}0';
    }
    final StringBuffer out = StringBuffer();
    if (hex.length >= 4 && hex.startsWith('FEFF')) {
      // Written as two bytes per letter, so read it as UTF-16.
      for (int i = 2; i + 4 <= hex.length; i += 4) {
        final int value = int.parse(hex.substring(i, i + 4), radix: 16);
        if (value != 0) {
          out.writeCharCode(value);
        }
      }
    } else {
      for (int i = 0; i + 2 <= hex.length; i += 2) {
        final int value = int.parse(hex.substring(i, i + 2), radix: 16);
        if (value != 0) {
          out.writeCharCode(value);
        }
      }
    }
    return _StringRead(out.toString(), end < content.length ? end + 1 : end);
  }

  /// Joins the lines of a page into paragraphs.
  static List<BookBlock> _paragraphs(List<String> lines) {
    final List<BookBlock> blocks = <BookBlock>[];
    final StringBuffer buffer = StringBuffer();
    for (final String line in lines) {
      final String text = line.trim();
      if (text.isEmpty) {
        _push(blocks, buffer);
        continue;
      }
      // A line that ends early, or ends a sentence, is the end of a paragraph.
      final bool endsSentence = RegExp(r'[.!?…:;"”’]$').hasMatch(text);
      if (buffer.isNotEmpty) {
        buffer.write(' ');
      }
      buffer.write(text);
      if (endsSentence && text.length < 90) {
        _push(blocks, buffer);
      }
    }
    _push(blocks, buffer);
    return blocks;
  }

  static void _push(List<BookBlock> blocks, StringBuffer buffer) {
    final String text = buffer.toString().trim();
    buffer.clear();
    if (text.isEmpty) {
      return;
    }
    blocks.add(BookBlock(runs: <BookRun>[BookRun(text)]));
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
        .trim();
    return base.isEmpty ? null : base;
  }
}

class _StringRead {
  const _StringRead(this.text, this.next);

  final String text;
  final int next;
}
