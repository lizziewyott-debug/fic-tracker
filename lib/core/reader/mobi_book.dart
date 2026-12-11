/// Reading MOBI and AZW3 files without another program.
///
/// Both are the same container: a list of records, where the text is squashed
/// with a simple method called PalmDOC. This file unpacks that text and turns it
/// into paragraphs. The original file is never changed.
///
/// Limits, said plainly: a book squashed with Amazon's own newer method
/// (HuffCdic) cannot be opened here, and pictures are not shown. The reader says
/// so and offers another file type instead.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models/enums.dart';
import 'book.dart';
import 'html_blocks.dart';

class MobiBook {
  const MobiBook._();

  /// The value at the start of a record that means "not squashed".
  static const int _compressionNone = 1;

  /// PalmDOC's own method. Most fan-made MOBI files use it.
  static const int _compressionPalmDoc = 2;

  /// Amazon's newer method. Not supported here.
  static const int _compressionHuffCdic = 17480;

  static BookDocument read(
    Uint8List bytes, {
    required DownloadFormat format,
    String? filePath,
    String? name,
  }) {
    if (bytes.length < 100) {
      throw const BookOpenException(
        'This file is too short to be a book.',
        suggestion: 'Download the work again from AO3.',
      );
    }
    final ByteData view = ByteData.sublistView(bytes);
    final String type = String.fromCharCodes(bytes.sublist(60, 64));
    if (!type.startsWith('BOOK') && !type.startsWith('TEXt')) {
      throw const BookOpenException(
        'This file is not a MOBI or AZW3 book. The file name may be wrong.',
        suggestion: 'Check the file in the download list.',
      );
    }

    final int recordCount = view.getUint16(76);
    if (recordCount < 2) {
      throw const BookOpenException(
        'This book has no text inside it.',
        suggestion: 'Download it again from AO3.',
      );
    }
    final List<int> offsets = <int>[];
    for (int i = 0; i < recordCount; i++) {
      final int at = 78 + (i * 8);
      if (at + 4 > bytes.length) {
        break;
      }
      offsets.add(view.getUint32(at));
    }

    Uint8List record(int index) {
      if (index < 0 || index >= offsets.length) {
        return Uint8List(0);
      }
      final int start = offsets[index];
      final int end =
          index + 1 < offsets.length ? offsets[index + 1] : bytes.length;
      if (start < 0 || start >= bytes.length || end <= start) {
        return Uint8List(0);
      }
      return Uint8List.sublistView(
          bytes, start, end > bytes.length ? bytes.length : end);
    }

    final Uint8List header = record(0);
    if (header.length < 16) {
      throw const BookOpenException(
        'This book is damaged: its first page is missing.',
        suggestion: 'Download it again from AO3.',
      );
    }
    final ByteData headerView = ByteData.sublistView(header);
    final int compression = headerView.getUint16(0);
    final int textLength = headerView.getUint32(4);
    final int textRecords = headerView.getUint16(8);
    final int encryption = headerView.getUint16(12);

    if (compression == _compressionHuffCdic) {
      throw const BookOpenException(
        'This book uses a newer Amazon packing method that Fic Tracker cannot '
        'read yet.',
        suggestion:
            'Download the EPUB file from AO3 for this work instead. EPUB opens '
            'fully.',
      );
    }
    if (compression != _compressionNone && compression != _compressionPalmDoc) {
      throw const BookOpenException(
        'This book is packed in a way Fic Tracker does not know.',
        suggestion: 'Download the EPUB file from AO3 instead.',
      );
    }
    if (encryption != 0) {
      throw const BookOpenException(
        'This book is locked to a shop account, so it cannot be opened here.',
        suggestion: 'Download the file directly from AO3.',
      );
    }

    // The MOBI header sits at the start of record 0, after the 16 byte PalmDOC
    // header, so the letter set is read from there.
    final String? encoding = _textEncoding(record(0));
    final BytesBuilder collected = BytesBuilder(copy: false);
    int written = 0;
    for (int i = 1; i <= textRecords && i < offsets.length; i++) {
      if (written >= textLength) {
        break;
      }
      final Uint8List chunk = record(i);
      final Uint8List plain =
          compression == _compressionPalmDoc ? _unpackPalmDoc(chunk) : chunk;
      collected.add(plain);
      written += plain.length;
    }
    final Uint8List rawText = collected.toBytes();
    String html = encoding == 'utf-8'
        ? utf8.decode(rawText, allowMalformed: true)
        : latin1.decode(rawText, allowInvalid: true);

    // The last record often carries a list of page breaks after the story, so
    // the text stops at the end of the page.
    final int end = html.lastIndexOf('</html>');
    if (end > 0) {
      html = html.substring(0, end + 7);
    }

    if (html.trim().isEmpty) {
      throw const BookOpenException(
        'This book opened, but Fic Tracker found no text in it.',
        suggestion: 'Download the EPUB file from AO3 instead.',
      );
    }

    final List<BookChapter> chapters = <BookChapter>[];
    final List<String> parts = html
        .split(RegExp(r'<mbp:pagebreak[^>]*>', caseSensitive: false))
        .where((String part) => part.trim().isNotEmpty)
        .toList();
    int number = 0;
    for (final String part in parts) {
      number++;
      final List<BookBlock> blocks = HtmlBlocks.parse(part);
      if (blocks.every((BookBlock block) => block.isEmpty)) {
        continue;
      }
      chapters.add(BookChapter(
        title: HtmlBlocks.firstHeading(part) ?? 'Part $number',
        blocks: blocks,
      ));
    }
    if (chapters.isEmpty) {
      final List<BookBlock> blocks = HtmlBlocks.parse(html);
      if (blocks.isEmpty) {
        throw const BookOpenException(
          'This book holds no readable text.',
          suggestion: 'Download the EPUB file from AO3 instead.',
        );
      }
      chapters.add(BookChapter(title: _plain(name) ?? 'Story', blocks: blocks));
    }

    return BookDocument(
      title: _plain(name) ?? 'Untitled story',
      chapters: chapters,
      format: format,
      filePath: filePath,
      note: 'Text only: pictures and the book\'s own layout are not shown.',
    );
  }

  /// The MOBI header says how the text is stored.
  static String? _textEncoding(Uint8List record) {
    if (record.length < 32) {
      return null;
    }
    final String mark = String.fromCharCodes(record.sublist(16, 20));
    if (mark != 'MOBI') {
      return null;
    }
    final int encoding = ByteData.sublistView(record).getUint32(28);
    return encoding == 65001 ? 'utf-8' : 'cp1252';
  }

  /// PalmDOC's simple squash: a back reference, a run of letters, or one byte.
  static Uint8List _unpackPalmDoc(Uint8List input) {
    final List<int> out = <int>[];
    int i = 0;
    while (i < input.length) {
      final int byte = input[i];
      i++;
      if (byte == 0x00) {
        out.add(0);
      } else if (byte <= 0x08) {
        final int count = byte;
        for (int n = 0; n < count && i < input.length; n++) {
          out.add(input[i]);
          i++;
        }
      } else if (byte <= 0x7f) {
        out.add(byte);
      } else if (byte <= 0xbf) {
        if (i >= input.length) {
          break;
        }
        final int nextByte = input[i];
        i++;
        final int pair = (byte << 8) | nextByte;
        int distance = (pair >> 3) & 0x07ff;
        final int length = (pair & 0x07) + 3;
        if (distance <= 0) {
          continue;
        }
        final int from = out.length - distance;
        if (from < 0) {
          continue;
        }
        for (int n = 0; n < length; n++) {
          final int at = from + n;
          if (at >= 0 && at < out.length) {
            out.add(out[at]);
          }
        }
      } else {
        out.add(0x20);
        out.add(byte ^ 0x80);
      }
    }
    return Uint8List.fromList(out);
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
