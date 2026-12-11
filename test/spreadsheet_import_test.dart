// ignore_for_file: prefer_const_constructors
/// Importing an old tracker spreadsheet: matching, notes, blanks and bad rows.
library;

import 'dart:typed_data';

import 'package:fic_tracker/core/export/xlsx_writer.dart';
import 'package:fic_tracker/core/import/spreadsheet_import.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Uint8List sheet(List<List<String>> rows) => WorkbookBuilder(<Sheet>[
      Sheet(
        name: 'Tracker',
        rows: <List<SheetCell>>[
          for (final List<String> row in rows)
            <SheetCell>[for (final String cell in row) SheetCell.text(cell)],
        ],
      ),
    ]).build();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  final List<Work> seeds = <Work>[];

  setUp(() async {
    library = await TestLibrary.open();
    seeds
      ..clear()
      ..add(Work(
        id: 1,
        ao3Id: '111',
        title: 'The First Work',
        workUrl: 'https://archiveofourown.org/works/111',
        wordCount: 5000,
        notes: 'my first note',
        authors: <Author>[Author(name: 'Ann')],
      ))
      ..add(Work(
        id: 2,
        title: 'The Second Work',
        notes: 'second note',
        authors: <Author>[Author(name: "O'Brien")],
      ));
    for (final Work seed in seeds) {
      await library.workDao.insert(seed);
    }
  });

  tearDown(() async {
    await library.dispose();
  });

  test('a row matches by AO3 link, then by title and author', () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title', 'Author', 'URL', 'Words'],
        <String>[
          'Different title',
          'Someone',
          'https://archiveofourown.org/works/111',
          '9000'
        ],
        <String>['the SECOND work!', 'O Brien', '', ''],
        <String>['A brand new work', 'Cee', '', '300'],
      ]),
      existing,
    );

    expect(preview.rows.length, 3);
    expect(preview.rows[0].action, ImportAction.update);
    expect(preview.rows[0].matchWorkId, isNotNull);
    expect(preview.rows[1].action, ImportAction.update,
        reason: 'title, any case or punctuation');
    expect(preview.rows[2].action, ImportAction.create);
    expect(preview.createCount, 1);
    expect(preview.updateCount, 2);
  });

  test('an empty cell never replaces what I have, and notes are joined',
      () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title', 'URL', 'Words', 'Notes'],
        <String>[
          'The First Work',
          'https://archiveofourown.org/works/111',
          '',
          'a newer note'
        ],
      ]),
      existing,
    );
    await SpreadsheetImporter(dao: library.workDao).apply(preview, existing);

    final Work? after = await library.workDao.findByAo3Id('111');
    expect(after!.wordCount, 5000,
        reason: 'the blank cell left the words alone');
    expect(after.notes, contains('my first note'));
    expect(after.notes, contains('a newer note'));
  });

  test('an empty title line is dropped and changes nothing', () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title', 'Author'],
        <String>['', 'Anon'],
      ]),
      existing,
    );
    expect(preview.rows, isEmpty);
    await SpreadsheetImporter(dao: library.workDao).apply(preview, existing);
    expect((await library.workDao.all()).length, 2);
  });

  test('a row with no title but a known link updates by the link', () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title', 'URL', 'Words'],
        <String>['', 'https://archiveofourown.org/works/111', '7000'],
      ]),
      existing,
    );
    expect(preview.rows.single.action, ImportAction.update);
    await SpreadsheetImporter(dao: library.workDao).apply(preview, existing);
    expect((await library.workDao.findByAo3Id('111'))!.wordCount, 7000);
  });

  test('a new row is added with its fandom, pairing and status', () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title', 'Author', 'Fandom', 'Pairing', 'Status', 'Rating'],
        <String>['New Story', 'Dee', 'Sage Fandom', 'A/B', 'Read', '5'],
      ]),
      existing,
    );
    final ImportOutcome outcome =
        await SpreadsheetImporter(dao: library.workDao)
            .apply(preview, existing);
    expect(outcome.created, 1);

    final Work fresh = (await library.workDao.all())
        .firstWhere((Work work) => work.title == 'New Story');
    expect(fresh.readingStatus, ReadingStatus.read);
    expect(fresh.personalRating, 5);
    expect(fresh.fandoms.single.name, 'Sage Fandom');
  });

  test('choosing no rows writes nothing', () async {
    final List<Work> existing = await library.workDao.all();
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Title'],
        <String>['Some work'],
      ]),
      existing,
    );
    final ImportOutcome outcome =
        await SpreadsheetImporter(dao: library.workDao)
            .apply(preview, existing, chosenLines: <int>{});
    expect(outcome.created, 0);
    expect((await library.workDao.all()).length, 2);
  });

  test('a spreadsheet with no title column is refused politely', () async {
    final ImportPreview preview = await SpreadsheetImporter(
      dao: library.workDao,
    ).preview(
      sheet(<List<String>>[
        <String>['Whatever', 'Else'],
        <String>['one', 'two'],
      ]),
      await library.workDao.all(),
    );
    expect(preview.rows, isEmpty);
  });
}
