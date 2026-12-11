/// Made-up story files for the reader tests.
///
/// Every file here is built in the test, so no real book and no real story ever
/// comes into the project. The text is invented.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A small, valid EPUB with one page per chapter.
Uint8List buildEpub({
  String title = 'A Made Up Story',
  String author = 'Made Up Author',
  List<String> chapterTitles = const <String>['Chapter One', 'Chapter Two'],
  List<String> chapterBodies = const <String>[
    'The lighthouse keeper counted the waves and wrote nothing down.',
    'At dawn the gulls argued about the weather, and the kettle sang.',
  ],
}) {
  final Archive archive = Archive();
  void add(String name, String text) {
    final List<int> bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('mimetype', 'application/epub+zip');
  add(
    'META-INF/container.xml',
    '<?xml version="1.0"?><container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
        '<rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>',
  );
  final StringBuffer manifest = StringBuffer();
  final StringBuffer spine = StringBuffer();
  for (int i = 0; i < chapterBodies.length; i++) {
    add(
      'OEBPS/ch$i.xhtml',
      '<html><head><title>${chapterTitles[i]}</title></head><body>'
          '<h2>${chapterTitles[i]}</h2><p>${chapterBodies[i]}</p>'
          '<p>Nothing else happened that day.</p>'
          '<script>alert("this must never run")</script>'
          '</body></html>',
    );
    manifest.write('<item id="c$i" href="ch$i.xhtml" '
        'media-type="application/xhtml+xml"/>');
    spine.write('<itemref idref="c$i"/>');
  }
  add(
    'OEBPS/content.opf',
    '<?xml version="1.0"?><package><metadata>'
        '<dc:title>$title</dc:title><dc:creator>$author</dc:creator>'
        '</metadata><manifest>$manifest</manifest><spine>$spine</spine></package>',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

/// A one-page HTML download, as AO3 offers it.
Uint8List buildHtml({
  String title = 'A Made Up Story',
  List<String> chapters = const <String>['First Part', 'Second Part'],
}) {
  final StringBuffer body = StringBuffer();
  for (final String chapter in chapters) {
    body.write('<h2>$chapter</h2><p>Words about $chapter.</p>');
  }
  return Uint8List.fromList(
    utf8.encode('<html><body><h1>$title</h1>$body</body></html>'),
  );
}

/// A plain text file with chapter headings.
Uint8List buildTxt() {
  return Uint8List.fromList(utf8.encode(
    'A Made Up Story\n\nChapter 1\n\nThe rain started early.\n\n'
    'Nobody minded.\n\nChapter 2\n\nBy noon the garden was a lake.\n',
  ));
}

/// A small Word file with two paragraphs in it.
Uint8List buildDocx() {
  final Archive archive = Archive();
  void add(String name, String text) {
    final List<int> bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('mimetype',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
  add(
    'word/document.xml',
    '<?xml version="1.0"?><w:document xmlns:w="urn:schemas-microsoft-com:'
        'office:word"><w:body>'
        '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Chapter One</w:t>'
        '</w:r></w:p>'
        '<w:p><w:r><w:t>The invented town had one street and two clocks.</w:t>'
        '</w:r></w:p></w:body></w:document>',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

/// A tiny PDF with one line of text in it, written by hand.
Uint8List buildPdf() {
  const String content =
      'BT /F1 12 Tf 72 720 Td (The invented harbour town) Tj '
      '0 -16 Td (The harbour bell rang twice.) Tj ET';
  final StringBuffer pdf = StringBuffer();
  pdf.write('%PDF-1.4\n');
  pdf.write('1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n');
  pdf.write('2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n');
  pdf.write('3 0 obj << /Type /Page /Parent 2 0 R /Contents 4 0 R >> endobj\n');
  pdf.write('4 0 obj << /Length ${content.length} >>\nstream\n');
  pdf.write(content);
  pdf.write('\nendstream\nendobj\n');
  pdf.write('trailer << /Root 1 0 R >>\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(pdf.toString()));
}

/// A MOBI file that is not squashed, so the test needs no Amazon method.
Uint8List buildMobi({
  String text = '<html><body><h1>Chapter One</h1>'
      '<p>The invented marsh was quiet.</p></body></html>',
  bool utf8Letters = false,
}) {
  // Record 0 is the PalmDOC header, then the MOBI header, as a real book has.
  final Uint8List header = Uint8List(16 + 232);
  final ByteData headerView = ByteData.sublistView(header);
  headerView.setUint16(0, 1); // no compression
  headerView.setUint16(8, 1); // one text record
  headerView.setUint16(10, 4096); // record size
  headerView.setUint16(12, 0); // not locked
  for (int i = 0; i < 4; i++) {
    header[16 + i] = 'MOBI'.codeUnitAt(i);
  }
  headerView.setUint32(20, 232); // MOBI header length
  headerView.setUint32(28, utf8Letters ? 65001 : 1252); // letter set
  final Uint8List body =
      Uint8List.fromList(utf8Letters ? utf8.encode(text) : latin1.encode(text));
  headerView.setUint32(4, body.length);

  const int headerSize = 78 + (2 * 8);
  const int record0 = headerSize;
  final int record1 = headerSize + header.length;
  final int total = record1 + body.length;
  final Uint8List file = Uint8List(total);
  final ByteData view = ByteData.sublistView(file);

  void writeText(int at, String value) {
    for (int i = 0; i < value.length; i++) {
      file[at + i] = value.codeUnitAt(i);
    }
  }

  writeText(0, 'Made Up Mobi');
  writeText(60, 'BOOK');
  writeText(64, 'MOBI');
  view.setUint16(76, 2);
  view.setUint32(78, record0);
  view.setUint32(78 + 8, record1);
  file.setRange(record0, record0 + header.length, header);
  file.setRange(record1, record1 + body.length, body);
  return file;
}
