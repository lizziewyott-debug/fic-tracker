/// The bulk actions added in stage 2: merge copies, the random pick, the gone
/// mark, and the queue and e-reader paths that need a device.
library;

import 'package:fic_tracker/core/ao3/gone/gone_check.dart';
import 'package:fic_tracker/core/library/bulk_actions.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/downloads/download_models.dart';
import 'package:fic_tracker/core/library/pick_hide.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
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
    String? ao3Id,
    String? notes,
    List<String> tags = const <String>[],
    ReadingStatus status = ReadingStatus.unread,
    bool isExternal = false,
  }) async {
    final int id = await library.workDao.insert(Work(
      title: title,
      ao3Id: ao3Id,
      notes: notes,
      readingStatus: status,
      isExternal: isExternal,
      tags: <Tag>[
        for (final String name in tags) Tag(name: name, kind: TagKind.freeform),
      ],
    ));
    return (await library.workDao.findById(id))!;
  }

  test('merge copies keeps one fic, folds the others in, and undo restores',
      () async {
    final Work keep = await add('A story', notes: 'my first note');
    final Work copy = await add(
      'A story',
      notes: 'a second note',
      tags: <String>['Fluff'],
    );
    final int before = (await library.workDao.all()).length;

    final BulkRun run = await actions.mergeCopies(
      <Work>[keep, copy],
      keepId: keep.id!,
    );

    expect(run.changed, isTrue);
    expect(run.applied, <int>[copy.id!]);
    final List<Work> after = await library.workDao.all();
    expect(after.length, before - 1);
    final Work merged = (await library.workDao.findById(keep.id!))!;
    expect(merged.notes, contains('first note'));
    expect(merged.notes, contains('second note'));
    expect(merged.tags.map((Tag tag) => tag.name), contains('Fluff'));

    await run.undo!.apply();

    final List<Work> back = await library.workDao.all();
    expect(back.length, before);
    expect(back.map((Work work) => work.id), contains(copy.id));
    final Work restored = (await library.workDao.findById(copy.id!))!;
    expect(restored.tags.map((Tag tag) => tag.name), contains('Fluff'));
    expect(restored.notes, 'a second note');
    expect((await library.workDao.findById(keep.id!))!.notes, 'my first note');
  });

  test('a merge needs a second copy and says so', () async {
    final Work one = await add('Only one');
    final BulkRun run = await actions.mergeCopies(<Work>[one], keepId: one.id!);
    expect(run.changed, isFalse);
    expect(run.skipped[one.id], contains('no other copy'));
  });

  test('hide from the random pick is remembered, and undo shows it again',
      () async {
    final Work a = await add('A');
    final Work b = await add('B');
    final PickHideStore store = PickHideStore(library.settings);

    final BulkRun run =
        await actions.setHiddenFromPicks(<Work>[a, b], hidden: true);

    expect(run.applied.length, 2);
    expect(await store.ids(), <int>{a.id!, b.id!});

    final BulkRun again =
        await actions.setHiddenFromPicks(<Work>[a], hidden: true);
    expect(again.changed, isFalse);
    expect(again.skipped[a.id], contains('already hidden'));

    await run.undo!.apply();
    expect(await store.ids(), isEmpty);
  });

  test('the random pick leaves out the fics I hid', () async {
    final Work hidden = await add('Hidden one');
    final Work open = await add('Open one');
    await actions.setHiddenFromPicks(<Work>[hidden], hidden: true);

    final OrgStore org = OrgStore(library.database, library.workDao);
    final Set<int> skip = await PickHideStore(library.settings).ids();
    for (int attempt = 0; attempt < 20; attempt++) {
      final Work? picked = await org.pickNextRead(skip: skip);
      expect(picked, isNotNull);
      expect(picked!.id, isNot(hidden.id));
      expect(picked.id, open.id);
    }
  });

  test('when every fic is hidden the random pick finds nothing', () async {
    final Work only = await add('Only one');
    await actions.setHiddenFromPicks(<Work>[only], hidden: true);
    final OrgStore org = OrgStore(library.database, library.workDao);
    expect(
      await org.pickNextRead(skip: await PickHideStore(library.settings).ids()),
      isNull,
    );
  });

  test('clearing the gone mark keeps the fic, and undo puts the mark back',
      () async {
    final Work gone = await add('Gone story', ao3Id: '123');
    final GoneCheckStore store = GoneCheckStore(library.settings);
    await store.save(
      gone.id!,
      GoneCheck(status: GoneStatus.gone, checkedAt: DateTime(2026, 1, 1)),
    );

    final BulkRun run = await actions.clearGoneCheck(<Work>[gone]);

    expect(run.applied, <int>[gone.id!]);
    expect(await store.forWork(gone.id!), isNull);
    expect(await library.workDao.findById(gone.id!), isNotNull);

    await run.undo!.apply();
    expect((await store.forWork(gone.id!))!.isGone, isTrue);
  });

  test('a fic with no mark is skipped, not counted', () async {
    final Work plain = await add('Never checked');
    final BulkRun run = await actions.clearGoneCheck(<Work>[plain]);
    expect(run.changed, isFalse);
    expect(run.skipped[plain.id], contains('no mark'));
  });

  test('an external bookmark is left out of a download, with the reason',
      () async {
    final Work external = await add('Elsewhere', isExternal: true);
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );

    final BulkRun run = await actions.queueDownloads(
      <Work>[external],
      queue: parts.downloadQueue,
      formats: <DownloadFormat>[DownloadFormat.epub],
    );

    expect(run.changed, isFalse);
    expect(run.skipped[external.id], contains('no file on AO3'));
  });

  test('a fic with no saved file is skipped for the e-reader, with the reason',
      () async {
    final Work work = await add('Not saved', ao3Id: '55');
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      rootFolder: library.directory.path,
    );

    final BulkRun run = await actions.sendToEreader(
      <Work>[work],
      downloads: parts.downloads,
      target: kEreaderTargets.first,
      folder: library.directory.path,
    );

    expect(run.changed, isFalse);
    expect(run.skipped[work.id], contains('Download this work first'));
  });
}
