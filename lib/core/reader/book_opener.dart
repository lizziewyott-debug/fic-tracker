/// Opens a story file and gives the reader something to show.
///
/// The file is read into memory and never written back, so an original download
/// always stays exactly as AO3 sent it. A file that will not open says why, in
/// plain words, and says what to try instead.
library;

import 'dart:io';
import 'dart:typed_data';

import '../models/enums.dart';
import 'book.dart';
import 'epub_book.dart';
import 'mobi_book.dart';
import 'pdf_book.dart';
import 'text_book.dart';

class BookOpener {
  const BookOpener();

  /// The formats this build can open.
  static const List<DownloadFormat> supported = <DownloadFormat>[
    DownloadFormat.epub,
    DownloadFormat.pdf,
    DownloadFormat.mobi,
    DownloadFormat.azw3,
    DownloadFormat.html,
    DownloadFormat.txt,
    DownloadFormat.docx,
  ];

  static bool canOpen(DownloadFormat format) => supported.contains(format);

  /// Opens one file from this device.
  Future<BookDocument> openFile(
    String path, {
    DownloadFormat? format,
    String? title,
  }) async {
    final File file = File(path);
    if (!await file.exists()) {
      throw const BookOpenException(
        'This file is not on this device any more.',
        suggestion: 'Download the work again from the download list.',
      );
    }
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on Object catch (error) {
      throw BookOpenException(
        'The file could not be read: $error',
        suggestion: 'Check that the file is not open in another program.',
      );
    }
    return openBytes(
      bytes,
      format: format ?? formatFromExtension(path),
      name: title ?? path.split(RegExp(r'[/\\]')).last,
      filePath: path,
    );
  }

  /// Opens bytes already in memory.
  BookDocument openBytes(
    Uint8List bytes, {
    DownloadFormat? format,
    String? name,
    String? filePath,
  }) {
    final DownloadFormat guessed = format ?? _sniff(bytes);
    switch (guessed) {
      case DownloadFormat.epub:
        return EpubBook.read(bytes, filePath: filePath, name: name);
      case DownloadFormat.pdf:
        return PdfBook.read(bytes, filePath: filePath, name: name);
      case DownloadFormat.mobi:
      case DownloadFormat.azw3:
        return MobiBook.read(
          bytes,
          format: guessed,
          filePath: filePath,
          name: name,
        );
      case DownloadFormat.html:
        return TextBook.readHtml(bytes, filePath: filePath, name: name);
      case DownloadFormat.docx:
        return TextBook.readDocx(bytes, filePath: filePath, name: name);
      case DownloadFormat.txt:
        return TextBook.readTxt(bytes, filePath: filePath, name: name);
      case DownloadFormat.other:
        // A file with an unknown type is read as text when it looks like text.
        if (_looksLikeText(bytes)) {
          return TextBook.readTxt(bytes, filePath: filePath, name: name);
        }
        throw const BookOpenException(
          'Fic Tracker does not know this file type.',
          suggestion:
              'Download the work as EPUB or HTML from AO3, or open the file in '
              'another program.',
        );
    }
  }

  /// The type a file name says it is.
  static DownloadFormat? formatFromExtension(String path) {
    final int dot = path.lastIndexOf('.');
    if (dot < 0) {
      return null;
    }
    final String extension = path.substring(dot + 1).toLowerCase();
    for (final DownloadFormat format in DownloadFormat.values) {
      if (format.extension == extension) {
        return format;
      }
    }
    return null;
  }

  /// Guesses the type from the first bytes, for a file with a wrong name.
  static DownloadFormat _sniff(Uint8List bytes) {
    if (bytes.length > 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46) {
      return DownloadFormat.pdf;
    }
    if (bytes.length > 64 &&
        String.fromCharCodes(bytes.sublist(60, 64)) == 'BOOK') {
      // A Palm book: MOBI or AZW3. Both are read the same way.
      return DownloadFormat.mobi;
    }
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      // A ZIP: an EPUB or a Word file. The names inside say which one it is.
      final String names = String.fromCharCodes(bytes);
      if (names.contains('word/document.xml')) {
        return DownloadFormat.docx;
      }
      return DownloadFormat.epub;
    }
    final String head = String.fromCharCodes(
      bytes.length > 600 ? bytes.sublist(0, 600) : bytes,
    ).toLowerCase();
    if (head.contains('<html') ||
        head.contains('<!doctype html') ||
        head.contains('<body')) {
      return DownloadFormat.html;
    }
    return DownloadFormat.other;
  }

  static bool _looksLikeText(Uint8List bytes) {
    final int limit = bytes.length > 4000 ? 4000 : bytes.length;
    int control = 0;
    for (int i = 0; i < limit; i++) {
      final int byte = bytes[i];
      if (byte == 0) {
        return false;
      }
      if (byte < 9 || (byte > 13 && byte < 32)) {
        control++;
      }
    }
    return control <= limit ~/ 50;
  }
}
