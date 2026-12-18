/// Bulk actions: each change, its skips, its undo, the history and select all.
library;

import 'package:fic_tracker/core/library/bulk_actions.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late BulkActions actions;

  setUp(() async {
    library = await TestLibrary.open();
    actions = BulkActions(
      database: library.database,
      works: library.workDao,
      settings: library.settings,
      columns: LibraryColumnStore(library.settings),
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  Future<Work> add(
    String title, {
    ReadingStatus status = ReadingStatus.unread,
    List<String> authors = const <String>[],
    List<String> freeformTags = const <String>[],
    DateTime? updatedAt,
  }) async {
    final int id = await library.workDao.insert(Work(
      title: title,
      readingStatus: status,
      updatedAt: updatedAt,
      authors: <Author>[
        for (final String name in authors) Author(name: name),
      ],
      tags: <Tag>[
        for (final String name in freeformTags)
          Tag(name: name, kind: TagKind.freeform),
      ],
    ));
    return (await library.workDao.findById(id))!;
  }

  test('reading status changes only the ticked fics, and undo puts it back',
      () async {
    final Work a = await add('A');
    final Work b = await add('B', status: ReadingStatus.read);

    final BulkRun run =
        await actions.setReadingStatus(<Work>[a, b], ReadingStatus.read);

    expect(run.applied, <int>[a.id!]);
    expect(run.skipped.keys, <int>[b.id!]);
    expect(run.skipped[b.id], contains('already'));
    expect((await library.workDao.findById(a.id!))!.readingStatus,
        ReadingStatus.read);

    await run.undo!.apply();
    expect((await library.workDao.findById(a.id!))!.readingStatus,
        ReadingStatus.unread);
  });

  test('every by-hand status change counts as a choice, and Undo removes it',
      () async {
    final Work a = await add('A', status: ReadingStatus.reading);
    final Work b = await add('B', status: ReadingStatus.read);
    final Work c = await add('C', status: ReadingStatus.unread);

    await actions.setReadingStatus(<Work>[a], ReadingStatus.unread);
    final BulkRun pendingRun =
        await actions.setReadingStatus(<Work>[b], ReadingStatus.pending);
    await actions.setReadingStatus(<Work>[c], ReadingStatus.read);

    final Set<int> answered =
        await StatusChoiceStore(library.settings).answered();
    expect(answered, containsAll(<int>[a.id!, b.id!, c.id!]));

    // Undo puts the old status back and forgets the marker it added.
    await pendingRun.undo!.apply();
    expect((await library.workDao.findById(b.id!))!.readingStatus,
        ReadingStatus.read);
    final Set<int> afterUndo =
        await StatusChoiceStore(library.settings).answered();
    expect(afterUndo, isNot(contains(b.id)));
    expect(afterUndo, containsAll(<int>[a.id!, c.id!]));
  });

  test('a value that is already there is skipped and not counted', () async {
    final Work a = await add('A', status: ReadingStatus.read);
    final BulkRun run =
        await actions.setReadingStatus(<Work>[a], ReadingStatus.read);
    expect(run.changed, isFalse);
    expect(run.applied, isEmpty);
    expect(run.skipped, contains(a.id));
  });

  test('favourite, priority, who recommended it, rating and undo', () async {
    final Work a = await add('A');

    BulkRun run = await actions.setFavourite(<Work>[a], true);
    expect((await library.workDao.findById(a.id!))!.isFavorite, isTrue);
    await run.undo!.apply();
    expect((await library.workDao.findById(a.id!))!.isFavorite, isFalse);

    run = await actions.setPriority(<Work>[a], Priority.high);
    expect((await library.workDao.findById(a.id!))!.priority, Priority.high);
    await run.undo!.apply();
    expect((await library.workDao.findById(a.id!))!.priority, Priority.none);

    run = await actions.setRecommendedBy(<Work>[a], 'Sam');
    expect((await library.workDao.findById(a.id!))!.recommendedBy, 'Sam');
    await run.undo!.apply();
    expect((await library.workDao.findById(a.id!))!.recommendedBy, isNull);

    run = await actions.setRating(<Work>[a], 4);
    expect((await library.workDao.findById(a.id!))!.personalRating, 4);
    await run.undo!.apply();
    expect((await library.workDao.findById(a.id!))!.personalRating, isNull);
  });

  test('a date started only, a date finished only, both, and undo', () async {
    final Work work = await add('A');
    final DateTime start = DateTime(2026, 1, 2);
    final DateTime end = DateTime(2026, 2, 3);

    BulkRun run = await actions.setDates(<Work>[work], started: start);
    Work read = (await library.workDao.findById(work.id!))!;
    expect(read.dateStarted, start);
    expect(read.dateFinished, isNull);
    await run.undo!.apply();
    read = (await library.workDao.findById(work.id!))!;
    expect(read.dateStarted, isNull);

    run = await actions.setDates(<Work>[work], finished: end);
    read = (await library.workDao.findById(work.id!))!;
    expect(read.dateFinished, end);
    expect(read.dateStarted, isNull);
    await run.undo!.apply();

    run = await actions.setDates(
      <Work>[work],
      started: start,
      finished: end,
    );
    read = (await library.workDao.findById(work.id!))!;
    expect(read.dateStarted, start);
    expect(read.dateFinished, end);
    expect(run.applied, <int>[work.id!]);

    await run.undo!.apply();
    read = (await library.workDao.findById(work.id!))!;
    expect(read.dateStarted, isNull);
    expect(read.dateFinished, isNull);
  });

  test('my labels, moods and tropes can be added and removed, with undo',
      () async {
    final Work a = await add('A');
    final Work b = await add('B');

    for (final TagKind kind in <TagKind>[
      TagKind.customLabel,
      TagKind.mood,
      TagKind.trope,
    ]) {
      final String name = 'My ${kind.name}';
      BulkRun run = await actions.addTag(<Work>[a, b], kind, name);
      expect(run.applied, <int>[a.id!, b.id!], reason: kind.name);

      Work read = (await library.workDao.findById(a.id!))!;
      expect(
        read.tags.where((Tag t) => t.kind == kind).map((Tag t) => t.name),
        contains(name),
      );

      // A second run skips both, because the tag is already there.
      final BulkRun again = await actions.addTag(<Work>[a, b], kind, name);
      expect(again.changed, isFalse);
      expect(again.skipped.length, 2);

      run = await actions.removeTag(<Work>[a, b], kind, name);
      expect(run.applied, <int>[a.id!, b.id!]);

      read = (await library.workDao.findById(a.id!))!;
      expect(
        read.tags.where((Tag t) => t.kind == kind).map((Tag t) => t.name),
        isNot(contains(name)),
      );

      await run.undo!.apply();
      read = (await library.workDao.findById(a.id!))!;
      expect(
        read.tags.where((Tag t) => t.kind == kind).map((Tag t) => t.name),
        contains(name),
      );
    }
  });

  test('a new shelf holds the fics, and a second add is skipped', () async {
    final Work a = await add('A');
    final Work b = await add('B');

    final BulkRun made =
        await actions.createShelfWith(<Work>[a, b], 'Winter reads');
    expect(made.applied.length, 2);

    final List<Map<String, Object?>> shelves =
        await library.database.db.query('shelves');
    expect(shelves.length, 1);
    final int shelfId = shelves.first['id']! as int;

    final List<Map<String, Object?>> rows = await library.database.db.query(
        'shelf_works',
        where: 'shelf_id = ?',
        whereArgs: <Object?>[shelfId]);
    expect(rows.length, 2);

    final BulkRun again = await actions.addToShelf(<Work>[a], shelfId, 'x');
    expect(again.changed, isFalse);
    expect(again.skipped, contains(a.id));

    final BulkRun removed =
        await actions.removeFromShelf(<Work>[a, b], shelfId, 'x');
    expect(removed.applied.length, 2);
    expect(
      (await library.database.db.query('shelf_works')).length,
      0,
    );

    await removed.undo!.apply();
    expect(
      (await library.database.db.query('shelf_works')).length,
      2,
    );

    await made.undo!.apply();
    expect((await library.database.db.query('shelves')).length, 0);
  });

  test('blocking authors and tags hides only, and undo unblocks', () async {
    final Work a = await add(
      'A',
      authors: <String>['Sam'],
      freeformTags: <String>['Angst', 'Fluff'],
    );

    final BulkRun authors = await actions.blockAuthors(<Work>[a]);
    expect(authors.changed, isTrue);
    final List<Map<String, Object?>> blockedAuthors = await library.database.db
        .query('blocked_terms', where: "kind = 'author'");
    expect(blockedAuthors.map((Map<String, Object?> r) => r['name']),
        contains('Sam'));
    await authors.undo!.apply();
    expect(
      (await library.database.db.query('blocked_terms')).isEmpty,
      isTrue,
    );

    final BulkRun tags = await actions.blockTags(<Work>[a]);
    expect(tags.changed, isTrue);
    expect(
      (await library.database.db.query('blocked_terms')).length,
      2,
      reason: 'both freeform tags are blocked',
    );
    await tags.undo!.apply();
    expect(
      (await library.database.db.query('blocked_terms')).isEmpty,
      isTrue,
    );
  });

  test('the history keeps the last 10, newest first, and can be cleared',
      () async {
    for (int i = 0; i < 11; i++) {
      final Work work = await add('Fic $i');
      await actions.setReadingStatus(
        <Work>[work],
        i.isEven ? ReadingStatus.read : ReadingStatus.dropped,
      );
    }

    final List<BulkHistoryEntry> recent = await actions.history.recent();
    expect(recent.length, BulkHistory.keep);
    expect(recent.first.at.isBefore(recent.last.at), isFalse);
    expect(recent.first.label, contains('reading status'));

    await actions.history.clear();
    expect(await actions.history.recent(), isEmpty);
  });

  test('idsFor reads every matching fic, past the list limit', () async {
    final List<Work> works = <Work>[
      for (int i = 0; i < 30; i++)
        await add(
          'Fic ${i.toString().padLeft(2, '0')}',
          updatedAt: DateTime(2026, 1, i + 1),
        ),
    ];

    final List<int> ids = await library.workDao.idsFor(
      const WorkQuery(limit: 5),
    );
    expect(ids.length, 30,
        reason: 'the limit is the screen size, not the list');
    expect(ids.toSet(), works.map((Work w) => w.id).toSet());

    final List<Work> first = await library.workDao.list(
      const WorkQuery(limit: 1),
    );
    expect(ids.first, first.first.id, reason: 'same order as the list');

    final List<int> byTitle = await library.workDao.idsFor(
      const WorkQuery(
        sort: WorkSort.title,
        ascending: true,
      ),
    );
    expect(byTitle.first, works.first.id);
    expect(byTitle.last, works.last.id);
  });
}
