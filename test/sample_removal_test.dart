/// Sample removal, import batches and provenance. No network.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/parse/parsed.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/sync/bookmark_mapper.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:fic_tracker/core/ficsync/sync_merge.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/library/bulk_actions.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/library/sample_removal.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Library {
  _Library(this.directory, this.database, this.workDao);

  final Directory directory;
  final AppDatabase database;
  final WorkDao workDao;

  Future<void> dispose() async {
    await database.close();
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  }
}

Future<_Library> _openLibrary() async {
  sqfliteFfiInit();
  final Directory directory =
      await Directory.systemTemp.createTemp('fic_removal_test_');
  final AppDatabase database = AppDatabase(
    filePath: p.join(directory.path, 'library.sqlite'),
    factory: databaseFactoryFfi,
  );
  await database.open();
  return _Library(directory, database, WorkDao.fromAppDatabase(database));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Library library;
  late SampleRemovalService service;
  late int backups;

  setUp(() async {
    library = await _openLibrary();
    backups = 0;
    service = SampleRemovalService(
      database: library.database.db,
      workDao: library.workDao,
      backup: (String note) async {
        backups++;
        return true;
      },
      activityLog: ActivityLog(rootFolder: library.directory.path),
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  Future<int> addWork({
    String? ao3Id,
    required String title,
    String? source,
    int? batchId,
    String? notes,
    List<Tag> tags = const <Tag>[],
    List<Author> authors = const <Author>[],
  }) async {
    return library.workDao.insert(Work(
      ao3Id: ao3Id,
      title: title,
      notes: notes,
      importSource: source,
      importBatchId: batchId,
      importBatchAt: batchId == null ? null : DateTime(2026, 12, 1),
      authors: authors,
      tags: tags,
    ));
  }

  test('existing fics with no source are treated as real and never offered',
      () async {
    final int real = await addWork(ao3Id: '910001', title: 'A real fic');
    final int sample = await addWork(
      ao3Id: 'sample-1',
      title: 'A sample fic',
      source: WorkSources.sample,
    );
    final int testData = await addWork(
      ao3Id: 'test-1',
      title: 'A test fic',
      source: WorkSources.test,
    );
    final int saved = await addWork(
      ao3Id: '910002',
      title: 'A saved page fic',
      source: WorkSources.savedPage,
    );

    final List<RemovalPreviewItem> preview = await service.previewSamples();
    expect(
      preview.map((RemovalPreviewItem i) => i.work.id).toSet(),
      <int>{sample, testData},
    );
    expect(preview.any((RemovalPreviewItem i) => i.work.id == real), isFalse);
    expect(preview.any((RemovalPreviewItem i) => i.work.id == saved), isFalse);
  });

  test('removal needs confirmation, backs up and refuses a real fic', () async {
    final int real = await addWork(ao3Id: '910010', title: 'Real');
    final int sample = await addWork(
      ao3Id: 'sample-2',
      title: 'Sample',
      source: WorkSources.sample,
    );

    await expectLater(
      service.removeWorks(<int>[sample], confirmed: false),
      throwsStateError,
    );
    await expectLater(
      service.removeWorks(<int>[real, sample], confirmed: true),
      throwsArgumentError,
    );
    expect(await library.workDao.findById(real), isNotNull);
    expect(await library.workDao.findById(sample), isNotNull);
    expect(backups, 0);

    final RemovalResult result =
        await service.removeWorks(<int>[sample], confirmed: true);
    expect(result.removedIds, <int>[sample]);
    expect(backups, 1);
    expect(await library.workDao.findById(real), isNotNull);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == sample),
      isFalse,
    );
  });

  test('a failed backup removes nothing', () async {
    final int sample = await addWork(
      ao3Id: 'sample-3',
      title: 'Sample',
      source: WorkSources.sample,
    );
    final SampleRemovalService failing = SampleRemovalService(
      database: library.database.db,
      workDao: library.workDao,
      backup: (String note) async => false,
    );

    await expectLater(
      failing.removeWorks(<int>[sample], confirmed: true),
      throwsStateError,
    );
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == sample),
      isTrue,
    );
  });

  test('removal keeps real fics, notes, tags and shelves; Undo puts it back',
      () async {
    final int real = await addWork(
      ao3Id: '910020',
      title: 'Real fic with my notes',
      notes: 'Keep these words',
      tags: const <Tag>[Tag(name: 'comfort read', kind: TagKind.bookmark)],
    );
    final int sample = await addWork(
      ao3Id: 'sample-4',
      title: 'Sample fic',
      source: WorkSources.sample,
      notes: 'Temp note',
      tags: const <Tag>[Tag(name: 'Sample Tag', kind: TagKind.bookmark)],
    );
    final int shelf =
        await library.database.db.insert('shelves', <String, Object?>{
      'name': 'Keepers',
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await library.database.db.insert('shelf_works', <String, Object?>{
      'shelf_id': shelf,
      'work_id': real,
      'added_at': DateTime.now().millisecondsSinceEpoch,
    });

    await service.removeWorks(<int>[sample], confirmed: true);
    final List<Work> visible = await library.workDao.list(const WorkQuery());
    expect(visible.map((Work w) => w.id), <int>[real]);
    expect(visible.single.notes, 'Keep these words');
    expect(visible.single.bookmarkTags.map((Tag t) => t.name),
        <String>['comfort read']);
    final List<Map<String, Object?>> shelves = await library.database.db
        .query('shelf_works', where: 'work_id = ?', whereArgs: <Object?>[real]);
    expect(shelves, hasLength(1));

    final int restored = await service.restoreTrash(<int>[sample]);
    expect(restored, 1);
    final Work? back = await library.workDao.findById(sample);
    expect(back, isNotNull);
    expect(back!.notes, 'Temp note');
    expect(back.bookmarkTags.map((Tag t) => t.name), <String>['Sample Tag']);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == sample),
      isTrue,
    );
  });

  test('a batch keeps earlier fics and flags fics I changed', () async {
    final int earlier = await addWork(ao3Id: '910030', title: 'Already here');
    final int batch = await service.startBatch(
      source: WorkSources.ao3Import,
      label: 'My bookmarks',
    );
    final int untouched = await addWork(
      ao3Id: '910031',
      title: 'Untouched batch fic',
      source: WorkSources.ao3Import,
      batchId: batch,
    );
    final int changed = await addWork(
      ao3Id: '910032',
      title: 'Changed batch fic',
      source: WorkSources.ao3Import,
      batchId: batch,
      notes: 'My own note',
    );
    await library.workDao.updateFields(changed, <String, Object?>{
      'reading_status': ReadingStatus.read.name,
    });
    await service.finishBatch(batch);

    final List<ImportBatch> batches = await service.listBatches();
    expect(batches.single.id, batch);
    expect(batches.single.addedCount, 2);

    final List<RemovalPreviewItem> preview = await service.previewBatch(batch);
    expect(preview.map((RemovalPreviewItem i) => i.work.id).toSet(),
        <int>{untouched, changed});
    final RemovalPreviewItem untouchedItem =
        preview.firstWhere((RemovalPreviewItem i) => i.work.id == untouched);
    final RemovalPreviewItem changedItem =
        preview.firstWhere((RemovalPreviewItem i) => i.work.id == changed);
    expect(untouchedItem.userChanged, isFalse);
    expect(changedItem.userChanged, isTrue);
    expect(changedItem.changeReasons, isNotEmpty);

    // Choosing only the untouched fic keeps the changed one and the earlier one.
    await service.removeBatchWorks(
      <int>[untouched],
      batch,
      confirmed: true,
    );
    expect(await library.workDao.findById(earlier), isNotNull);
    expect(await library.workDao.findById(changed), isNotNull);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == untouched),
      isFalse,
    );

    // A fic that was here before the batch cannot be removed through it.
    await expectLater(
      service.removeBatchWorks(<int>[earlier], batch, confirmed: true),
      throwsArgumentError,
    );
    expect(await library.workDao.findById(earlier), isNotNull);
  });

  test('find possible sample fics suggests with reasons and removes nothing',
      () async {
    final Work legacy = SampleData.generate(1, randomSeed: 9, source: null)
        .first
        .copyWith(ao3Id: 'legacy-sample-1');
    final int legacyId = await library.workDao.insert(legacy);

    final int titleOnly = await addWork(
      ao3Id: '910040',
      title: 'Quiet Harbor',
      authors: const <Author>[Author(name: 'A Real Author')],
      tags: const <Tag>[Tag(name: 'A Real Fandom', kind: TagKind.fandom)],
    );
    final int realId = await addWork(
      ao3Id: '910041',
      title: 'A normal real story',
      authors: const <Author>[Author(name: 'A Real Author')],
      tags: const <Tag>[Tag(name: 'A Real Fandom', kind: TagKind.fandom)],
    );

    final List<SampleSuggestion> suggestions =
        await service.findPossibleSampleFics();
    expect(
        suggestions.map((SampleSuggestion s) => s.work.id), contains(legacyId));
    expect(suggestions.any((SampleSuggestion s) => s.work.id == titleOnly),
        isFalse,
        reason: 'a title alone is never enough');
    expect(
        suggestions.any((SampleSuggestion s) => s.work.id == realId), isFalse);
    expect(
      suggestions
          .firstWhere((SampleSuggestion s) => s.work.id == legacyId)
          .reasons,
      isNotEmpty,
    );
    // Nothing was selected or removed.
    expect((await library.workDao.list(const WorkQuery())).length, 3);
  });

  test('the removal marker syncs as removed and does not come back', () async {
    const SyncMerger merger = SyncMerger();
    final Work local = Work(
      ao3Id: 'sample-sync',
      syncId: 'sync-sample',
      title: 'Sample',
      importSource: WorkSources.sample,
      sampleRemoved: true,
      updatedAt: DateTime(2026, 12, 2),
      createdAt: DateTime(2026, 12, 1),
    );
    final Work other = local.copyWith(
      sampleRemoved: false,
      updatedAt: DateTime(2026, 12, 1),
    );
    final WorkMerge merged = merger.merge(
      theirs: SyncWork(
        syncId: 'sync-sample',
        map: other.toMap(),
        tags: const <Tag>[],
        authors: const <Author>[],
      ),
      mine: local,
    );
    expect(merged.build().sampleRemoved, isTrue);

    // A newly imported work carrying the marker is hidden from lists and is
    // in the trash here too.
    final int imported = await library.workDao.insert(
      local.copyWith(ao3Id: 'sample-sync-2', syncId: 'sync-sample-2'),
    );
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == imported),
      isFalse,
    );
    final List<Map<String, Object?>> trashRows = await library.database.db
        .query('trash', where: 'work_id = ?', whereArgs: <Object?>[imported]);
    expect(trashRows, hasLength(1));
    expect(await service.restoreTrash(<int>[imported]), 1);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == imported),
      isTrue,
    );
    // Existing null-source real work is still visible.
    final int real = await addWork(ao3Id: '910050', title: 'Real stays');
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == real),
      isTrue,
    );
  });

  test('restoring a removed sample from the trash makes it visible again',
      () async {
    final int sample = await addWork(
      ao3Id: 'sample-trash',
      title: 'Removed sample',
      source: WorkSources.sample,
    );
    await service.removeWorks(<int>[sample], confirmed: true);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == sample),
      isFalse,
    );

    final BulkActions actions = BulkActions(
      database: library.database,
      works: library.workDao,
      settings: SettingsDao.fromAppDatabase(library.database),
      columns:
          LibraryColumnStore(SettingsDao.fromAppDatabase(library.database)),
    );
    await actions.restoreFromTrash(await actions.trashed());

    expect((await library.workDao.findById(sample))!.sampleRemoved, isFalse);
    expect(
      (await library.workDao.list(const WorkQuery()))
          .any((Work w) => w.id == sample),
      isTrue,
    );
  });

  test('a new import gets its source and batch, and a merge keeps its origin',
      () async {
    const BookmarkMapper mapper = BookmarkMapper();
    const ParsedBookmark bookmark = ParsedBookmark(
      workUrl: 'https://archiveofourown.org/works/920001',
      title: 'Imported fic',
      ao3Id: '920001',
    );
    final Work fresh = mapper.newFromBookmark(
      bookmark,
      source: WorkSources.ao3Import,
      importBatchId: 7,
      importBatchAt: DateTime(2026, 12, 3),
    );
    expect(fresh.importSource, WorkSources.ao3Import);
    expect(fresh.importBatchId, 7);
    expect(fresh.importBatchAt, DateTime(2026, 12, 3));

    final Work older = fresh.copyWith(
      id: 1,
      importSource: WorkSources.savedPage,
      importBatchId: 3,
    );
    final Work merged = mapper.merge(older, bookmark);
    expect(merged.importSource, WorkSources.savedPage);
    expect(merged.importBatchId, 3);
    // A saved-page import and a demo work are not sample removal targets.
    expect(
      WorkSources.isSampleOrTest(WorkSources.savedPage),
      isFalse,
    );
    expect(WorkSources.isSampleOrTest(WorkSources.demo), isFalse);
    expect(WorkSources.isSampleOrTest(null), isFalse);
    expect(WorkSources.isSampleOrTest(WorkSources.sample), isTrue);
    expect(WorkSources.isSampleOrTest(WorkSources.test), isTrue);
  });

  test(
      'a version 13 library upgrades to the current version and keeps every row',
      () async {
    sqfliteFfiInit();
    final Directory dir =
        await Directory.systemTemp.createTemp('fic_removal_upgrade_');
    addTearDown(() async {
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
    });
    final String path = p.join(dir.path, 'library.sqlite');
    final AppDatabase old = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
      schemaVersion: 13,
      migrationSteps: kMigrationSteps
          .where((MigrationStep step) => step.version <= 13)
          .toList(),
    );
    await old.open();
    await old.db.insert('works', <String, Object?>{
      'ao3_id': '910060',
      'title': 'An old real fic',
      'notes': 'Old note',
      'created_at': 1,
      'updated_at': 2,
    });
    await old.close();

    final AppDatabase upgraded =
        AppDatabase(filePath: path, factory: databaseFactoryFfi);
    await upgraded.open();
    addTearDown(upgraded.close);
    final List<Map<String, Object?>> versionRows =
        await upgraded.db.rawQuery('PRAGMA user_version');
    expect(versionRows.first.values.first, kSchemaVersion);
    final Set<String> runColumns =
        (await upgraded.db.rawQuery('PRAGMA table_info(sync_runs)'))
            .map((Map<String, Object?> r) => r['name']! as String)
            .toSet();
    expect(runColumns, contains('works_skipped'));
    final Set<String> columns =
        (await upgraded.db.rawQuery('PRAGMA table_info(works)'))
            .map((Map<String, Object?> r) => r['name']! as String)
            .toSet();
    expect(
      columns,
      containsAll(<String>[
        'import_source',
        'import_batch_id',
        'import_batch_at',
        'user_edited_at',
        'sample_removed',
      ]),
    );
    final List<Map<String, Object?>> tables = await upgraded.db
        .rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'");
    expect(tables.map((Map<String, Object?> r) => r['name']),
        contains('import_batches'));
    final List<Map<String, Object?>> rows = await upgraded.db
        .query('works', where: 'ao3_id = ?', whereArgs: <Object?>['910060']);
    expect(rows, hasLength(1));
    expect(rows.single['notes'], 'Old note');
    expect(rows.single['import_source'], isNull);
    expect(rows.single['sample_removed'], 0);
    final List<Work> works = await WorkDao.fromAppDatabase(upgraded).all();
    expect(works.single.importSource, isNull);
  });
}
