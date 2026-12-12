/// The trash: a fic leaves every list, stays in the library, and comes back.
library;

import 'package:fic_tracker/core/library/bulk_actions.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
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

  Future<Work> add(String title) async {
    final int id = await library.workDao.insert(Work(title: title));
    return (await library.workDao.findById(id))!;
  }

  test('a fic in the trash leaves the list but stays in the library', () async {
    final Work a = await add('A');
    final Work b = await add('B');
    final Work c = await add('C');

    final BulkRun run = await actions.moveToTrash(<Work>[a]);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await actions.moveToTrash(<Work>[b]);
    expect(run.applied.length, 1);
    expect(await actions.trashCount(), 2);

    final List<Work> list = await library.workDao.list(const WorkQuery());
    expect(list.map((Work w) => w.title), <String>['C']);
    expect(await library.workDao.count(const WorkQuery()), 1);
    expect(
      await library.workDao.idsFor(const WorkQuery()),
      <int>[c.id!],
    );

    final List<Work> all = await library.workDao.all();
    expect(all.length, 3, reason: 'a backup and an export keep every fic');

    final List<Work> trashed = await actions.trashed();
    expect(trashed.map((Work w) => w.title).toSet(), <String>{'A', 'B'});
    expect(trashed.first.title, 'B', reason: 'newest first');
  });

  test('undo puts the fic back in the list', () async {
    final Work a = await add('A');
    final BulkRun run = await actions.moveToTrash(<Work>[a]);

    await run.undo!.apply();

    expect(await actions.trashCount(), 0);
    expect(await library.workDao.count(const WorkQuery()), 1);
    expect((await actions.trashed()).isEmpty, isTrue);
  });

  test('restore puts a fic back, and its undo returns it to the trash',
      () async {
    final Work a = await add('A');
    await actions.moveToTrash(<Work>[a]);
    final Work trashed = (await actions.trashed()).first;

    final BulkRun back = await actions.restoreFromTrash(<Work>[trashed]);
    expect(back.applied, <int>[a.id!]);
    expect(await actions.trashCount(), 0);
    expect(await library.workDao.count(const WorkQuery()), 1);

    await back.undo!.apply();
    expect(await actions.trashCount(), 1);
    expect(await library.workDao.count(const WorkQuery()), 0);
  });

  test('moving the same fic twice is skipped, not repeated', () async {
    final Work a = await add('A');
    await actions.moveToTrash(<Work>[a]);
    final Work trashed = (await actions.trashed()).first;

    final BulkRun again = await actions.moveToTrash(<Work>[trashed]);
    expect(again.changed, isFalse);
    expect(again.skipped, contains(a.id));
    expect(await actions.trashCount(), 1);
  });
}
