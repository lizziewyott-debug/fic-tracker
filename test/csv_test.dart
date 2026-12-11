// ignore_for_file: prefer_const_constructors
/// CSV rules: quoting, line breaks, the byte order mark and every field.
library;

import 'package:fic_tracker/core/export/csv_export.dart';
import 'package:fic_tracker/core/export/export_rows.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

Work sample() => Work(
      ao3Id: '42',
      title: 'A story, with a comma',
      workUrl: 'https://archiveofourown.org/works/42',
      notes: 'Line one\nLine two, with "quotes"',
      wordCount: 1200,
      readingStatus: ReadingStatus.reading,
      personalRating: 4,
      tags: const <Tag>[
        Tag(name: 'Sage Fandom', kind: TagKind.fandom),
        Tag(name: 'A/B', kind: TagKind.relationship),
        Tag(name: 'my bookmark', kind: TagKind.bookmark),
      ],
    );

void main() {
  test('a field with a comma or a quote is quoted, and quotes are doubled', () {
    expect(csvField('plain'), 'plain');
    expect(csvField('a,b'), '"a,b"');
    expect(csvField('say "hi"'), '"say ""hi"""');
    expect(csvField('two\nlines'), '"two\nlines"');
  });

  test('the text starts with a byte order mark and has one line per work', () {
    final String text = csvFor(<Work>[sample(), sample()]);
    expect(text.startsWith('\uFEFF'), isTrue);
    final List<String> lines = text
        .replaceFirst('\uFEFF', '')
        .split('\r\n')
        .where((String line) => line.isNotEmpty)
        .toList();
    expect(lines.length, 3, reason: 'a header and two works');
  });

  test('every column has a value for every work', () {
    final List<List<ExportCell>> rows = exportRows(<Work>[sample()]);
    expect(rows.single.length, kExportHeaders.length);
  });

  test('numbers stay numbers and the main facts are there', () {
    final List<ExportCell> row = exportRows(<Work>[sample()]).single;
    expect(row[kExportHeaders.indexOf('Words')].number, 1200);
    expect(row[kExportHeaders.indexOf('Title')].text, 'A story, with a comma');
    expect(row[kExportHeaders.indexOf('My bookmark tags')].text, 'my bookmark');
    expect(row[kExportHeaders.indexOf('Relationships')].text, 'A/B');
    expect(row[kExportHeaders.indexOf('Reading status')].text,
        ReadingStatus.reading.label);
  });

  test('a line break inside a note stays inside one field', () {
    final String text = csvFor(<Work>[sample()]);
    expect(text.contains('"Line one\nLine two, with ""quotes"""'), isTrue);
  });
}
