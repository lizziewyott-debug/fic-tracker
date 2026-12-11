// ignore_for_file: prefer_const_constructors
/// The hand-written .xlsx writer and reader: write a workbook, read it back.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fic_tracker/core/export/sheets_export.dart';
import 'package:fic_tracker/core/export/xlsx_writer.dart';
import 'package:fic_tracker/core/import/xlsx_reader.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

Work work(String title, String author, {int words = 1000}) => Work(
      ao3Id: title.hashCode.abs().toString(),
      title: title,
      wordCount: words,
      readingStatus: ReadingStatus.read,
      dateFinished: DateTime(2026, 3, 4),
      authors: <Author>[Author(name: author)],
      tags: const <Tag>[
        Tag(name: 'Sage Fandom', kind: TagKind.fandom),
        Tag(name: 'A/B', kind: TagKind.relationship),
      ],
      workUrl: 'https://archiveofourown.org/works/1',
    );

String part(Uint8List bytes, String name) {
  final Archive archive = ZipDecoder().decodeBytes(bytes);
  for (final ArchiveFile file in archive.files) {
    if (file.name == name) {
      return utf8.decode(file.content as List<int>);
    }
  }
  throw StateError('no $name');
}

void main() {
  test('a workbook writes and reads back with the same cells', () {
    final Uint8List bytes = WorkbookBuilder(<Sheet>[
      Sheet(
        name: 'First',
        autoFilter: true,
        rows: <List<SheetCell>>[
          <SheetCell>[
            SheetCell.text('Title', bold: true),
            SheetCell.text('Words', bold: true)
          ],
          <SheetCell>[SheetCell.text('A & B <story>'), SheetCell.number(1234)],
          <SheetCell>[SheetCell.text(''), SheetCell.formula('SUM(B2:B2)')],
        ],
      ),
      Sheet(name: 'Second', rows: <List<SheetCell>>[
        <SheetCell>[SheetCell.text('x')],
      ]),
    ]).build();

    final SheetData data = readWorkbook(bytes);
    expect(data.names, <String>['First', 'Second']);
    expect(data.rows.first, <String>['Title', 'Words']);
    expect(data.rows[1][0], 'A & B <story>');
    expect(data.rows[1][1], '1234');
  });

  test('the sheet part holds the filter, the frozen row and the formula', () {
    final Uint8List bytes = WorkbookBuilder(<Sheet>[
      Sheet(
        name: 'Library',
        autoFilter: true,
        rows: <List<SheetCell>>[
          <SheetCell>[SheetCell.text('Title')],
          <SheetCell>[SheetCell.text('One')],
        ],
      ),
      Sheet(name: 'Totals', rows: <List<SheetCell>>[
        <SheetCell>[SheetCell.formula('SUM(Library!A:A)')],
      ]),
    ]).build();
    final String first = part(bytes, 'xl/worksheets/sheet1.xml');
    expect(first.contains('autoFilter'), isTrue);
    expect(first.contains('state="frozen"'), isTrue);
    expect(part(bytes, 'xl/worksheets/sheet2.xml').contains('<f>SUM'), isTrue);
  });

  test('a link to AO3 becomes a hyperlink', () {
    final Uint8List bytes = WorkbookBuilder(<Sheet>[
      Sheet(name: 'Links', rows: <List<SheetCell>>[
        <SheetCell>[
          SheetCell.text('https://archiveofourown.org/works/1',
              link: 'https://archiveofourown.org/works/1'),
        ],
      ]),
    ]).build();
    expect(
        part(bytes, 'xl/worksheets/sheet1.xml').contains('<hyperlink'), isTrue);
    expect(
      part(bytes, 'xl/worksheets/_rels/sheet1.xml.rels')
          .contains('TargetMode="External"'),
      isTrue,
    );
  });

  test('the Google Sheets workbook has the eight tabs in order', () {
    final Uint8List bytes = buildSheetsWorkbook(
      <Work>[work('One', 'Ann'), work('Two', 'Bo', words: 2500)],
    );
    final SheetData data = readWorkbook(bytes);
    expect(data.names, <String>[
      'Dashboard',
      'Story Log',
      'Currently Reading',
      'WIP Tracker',
      'TBR List',
      'Reading Goals',
      'Fandom and Tag Stats',
      'Reading Bingo',
    ]);
  });

  test('the dashboard totals point at the Story Log with formulas', () {
    final Uint8List bytes = buildSheetsWorkbook(<Work>[work('One', 'Ann')]);
    final String dashboard = part(bytes, 'xl/worksheets/sheet1.xml');
    expect(dashboard.contains("<f>COUNTA('Story Log'!A:A)-1</f>"), isTrue);
    expect(dashboard.contains("SUM('Story Log'!\$K)"), isTrue);
  });

  test('the bingo tab carries the default card and its free space', () {
    final Uint8List bytes = buildSheetsWorkbook(<Work>[]);
    final Archive archive = ZipDecoder().decodeBytes(bytes);
    final String bingo = utf8.decode(
      archive.files
          .firstWhere((ArchiveFile f) => f.name == 'xl/worksheets/sheet8.xml')
          .content as List<int>,
    );
    expect(bingo.contains('Rarepair'), isTrue);
    expect(bingo.contains('FREE SPACE'), isTrue);
  });
}
