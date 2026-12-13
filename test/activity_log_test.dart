/// The activity log: entries, search, a bug report without titles, and undo.
library;

import 'dart:io';

import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  test('entries are kept newest first and can be searched', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);

    await log.add(
      kind: ActivityKind.bulk,
      action: 'set the reading status',
      summary: 'Marked "A Long Fic" as read',
    );
    await Future<void>.delayed(const Duration(milliseconds: 3));
    await log.add(
      kind: ActivityKind.tagEdit,
      action: 'changed bookmark tags',
      summary: 'Added "Slow Burn" to "Another Fic"',
    );

    final List<ActivityEntry> all = await log.list();
    expect(all.length, 2);
    expect(all.first.action, 'changed bookmark tags');

    expect((await log.list(search: 'reading')).length, 1);
    expect((await log.list(kind: ActivityKind.tagEdit)).length, 1);
    expect((await log.list(search: 'no such word')).isEmpty, isTrue);
  });

  test('a bug report keeps no titles, notes or folder paths', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);
    await log.add(
      kind: ActivityKind.bulk,
      action: 'added a private note',
      summary: 'Secret note "the ending made me cry" on "My Fic"',
    );

    final String report = log.reportText(await log.list());
    expect(report.contains('My Fic'), isFalse);
    expect(report.contains('the ending made me cry'), isFalse);
    expect(report.contains(library.directory.path), isFalse);
    expect(report.contains('added a private note'), isTrue);
    expect(report.contains('cannot be undone'), isTrue);
  });

  test('a change can be put back from the log', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao.insert(
      SampleData.generate(1, randomSeed: 31).first,
    );
    await library.workDao.updateFields(id, <String, Object?>{
      'personal_rating': 5,
      'notes': 'changed by a bulk action',
    });

    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);
    final ActivityEntry entry = await log.add(
      kind: ActivityKind.bulk,
      action: 'set the rating',
      summary: 'Rated one fic',
      undo: <String, Object?>{
        'fields': <Object?>[
          <String, Object?>{
            'work_id': id,
            'field': 'personal_rating',
            'before': null,
          },
          <String, Object?>{
            'work_id': id,
            'field': 'notes',
            'before': 'old note',
          },
          // Not a field the log may write, so it is ignored.
          <String, Object?>{
            'work_id': id,
            'field': 'id',
            'before': 999,
          },
        ],
      },
    );

    expect(ActivityUndo.canUndo(entry), isTrue);
    final bool done = await ActivityUndo(library.workDao).apply(entry);
    expect(done, isTrue);

    final work = await library.workDao.findById(id);
    expect(work!.personalRating, isNull);
    expect(work.notes, 'old note');
    expect(work.id, id);

    await log.markUndone(entry.id);
    final ActivityEntry after = (await log.list()).first;
    expect(after.undone, isTrue);
    expect(ActivityUndo.canUndo(after), isFalse);
  });

  test('an import says it cannot be undone', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);
    final ActivityEntry entry = await log.add(
      kind: ActivityKind.import,
      action: 'imported an AO3 bookmark file',
      summary: 'Brought in 120 fics',
    );
    expect(entry.undoable, isFalse);
    expect(ActivityUndo.canUndo(entry), isFalse);
  });

  test('one damaged line costs one entry, not the log', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);
    await log.add(kind: ActivityKind.backup, action: 'made a backup');
    await File('${library.directory.path}/activity-log.jsonl')
        .writeAsString('this is not json\n', mode: FileMode.append);
    await log.add(kind: ActivityKind.restore, action: 'restored a backup');

    final List<ActivityEntry> entries = await log.list();
    expect(entries.length, 2);
  });

  test('the log stays out of the library database', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final ActivityLog log = ActivityLog(rootFolder: library.directory.path);
    await log.add(
      kind: ActivityKind.flag,
      action: 'flagged a fic',
      summary: 'A fic title',
    );

    final Map<String, String> settings = await library.settings.readAll();
    expect(
      settings.values.any((String value) => value.contains('A fic title')),
      isFalse,
    );
  });
}
