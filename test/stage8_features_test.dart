/// Stage 8 feature tests with made-up data: simplified sync reports, tag
/// renames, page-level resume, rollback, test restore and local `.ficsync`
/// transfer between two devices.
library;

import 'dart:io';

import 'package:fic_tracker/core/ao3/page_import/page_import_progress.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/ficsync/sync_service.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/safety/activity_log.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_report.dart';
import 'package:fic_tracker/core/tags/tag_batch_service.dart';
import 'package:fic_tracker/core/tags/tag_batch_store.dart';
import 'package:fic_tracker/core/tags/tag_workshop.dart';
import 'package:fic_tracker/core/updates/rollback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

Work _bookmark(String title, String ao3Id, String tags, {String? note}) => Work(
      title: title,
      ao3Id: ao3Id,
      bookmarkId: ao3Id,
      importSource: WorkSources.ao3Import,
      bookmarkTagsAo3: tags,
      notes: note,
      readingStatus: ReadingStatus.read,
      tags: <Tag>[
        const Tag(name: 'Made-up Fandom', kind: TagKind.fandom, position: 0),
        for (int i = 0; i < tags.split(',').length; i++)
          Tag(
            name: tags.split(',')[i].trim(),
            kind: TagKind.bookmark,
            position: 1 + i,
          ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tag rename applies in the app with Undo and never touches the AO3 copy',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(<Work>[
      _bookmark('The Lantern Keeper', '9101', 'Comfort Read, Favourite'),
      _bookmark('The Second Door', '9102', 'comfort  read'),
    ]);
    final List<Work> works = await library.workDao.all();
    final List<TagChangeRow> rows = buildTagReplacePlan(
      works,
      <String>{'comfort read'},
      'Cozy Read',
    );
    expect(rows, hasLength(2));

    final TagLocalTagService service = TagLocalTagService(
      workDao: library.workDao,
      history: TagLocalHistoryStore.fromAppDatabase(library.database),
      activityLog: ActivityLog(rootFolder: library.directory.path),
    );
    final TagLocalApplyResult result = await service.apply(
      rows: rows,
      description: 'Renamed Comfort Read to Cozy Read',
    );
    expect(result.count, 2);
    final Work first = (await library.workDao.findByAo3Id('9101'))!;
    expect(bookmarkTagNames(first), <String>['Cozy Read', 'Favourite']);
    expect(first.bookmarkTagsAo3, 'Comfort Read, Favourite',
        reason: 'nothing is sent to AO3 by a local apply');
    expect(await library.workDao.totalCount(), 2);

    expect(await service.undoBatch(result.batchId), 2);
    final Work back = (await library.workDao.findByAo3Id('9101'))!;
    expect(bookmarkTagNames(back), <String>['Comfort Read', 'Favourite']);
  });

  test('sync report keeps a history, filters changes and hides the user name',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final SyncReportStore store = SyncReportStore(library.settings);
    final SyncReport older = SyncReport(
      kind: SyncKind.routine,
      startedAt: DateTime(2026, 3, 1, 9),
      finishedAt: DateTime(2026, 3, 1, 9, 2),
      worksSeen: 4,
      pagesRead: 1,
      worksNew: 1,
      changes: const <SyncFicChange>[
        SyncFicChange(
          workId: 1,
          title: 'First Made-up Fic',
          types: <SyncChangeType>{SyncChangeType.newFic},
          details: <String>['Added to the library'],
        ),
      ],
      health: const SyncHealthReport(
        pages: <SyncHealthPage>[
          SyncHealthPage(page: 1, found: 4, withTags: 2),
        ],
        totalFound: 4,
        totalWithTags: 2,
        wholeList: true,
      ),
    );
    final SyncReport newer = SyncReport(
      kind: SyncKind.full,
      startedAt: DateTime(2026, 3, 2, 10),
      finishedAt: DateTime(2026, 3, 2, 10, 5),
      worksSeen: 5,
      pagesRead: 2,
      worksChanged: 1,
      worksFlagged: 1,
      changes: const <SyncFicChange>[
        SyncFicChange(
          workId: 2,
          title: 'Second Made-up Fic',
          types: <SyncChangeType>{
            SyncChangeType.newChapter,
            SyncChangeType.hiddenOrDeleted,
          },
          details: <String>['Chapters 1 to 2', 'Hidden on AO3'],
        ),
      ],
      health: const SyncHealthReport(
        pages: <SyncHealthPage>[
          SyncHealthPage(page: 1, found: 3, withTags: 1),
          SyncHealthPage(page: 2, found: 2, withTags: 1),
        ],
        ao3Count: 5,
        totalFound: 5,
        totalWithTags: 2,
        wholeList: true,
      ),
    );

    await store.add(older);
    await store.add(newer);
    final List<SyncReport> history = await store.load();
    expect(history, hasLength(2));
    expect(history.first.kind, SyncKind.full);
    expect(
        (await store.latest())!.changesOf(<SyncChangeType>{
          SyncChangeType.newChapter,
        }),
        hasLength(1));
    expect(
        (await store.latest())!.changesOf(<SyncChangeType>{
          SyncChangeType.newFic,
        }),
        isEmpty);

    final SyncReport latest = (await store.latest())!;
    expect(latest.health.totalFound, 5);
    expect(latest.health.pages, hasLength(2));
    expect(latest.toJson().toString(), isNot(contains('tester')));
    final String diagnostic = latest.health.toDiagnosticText();
    expect(diagnostic, contains('Bookmarks found: 5'));
    expect(diagnostic, isNot(contains('tester')));

    final Directory folder =
        await Directory.systemTemp.createTemp('stage8_diag_');
    addTearDown(() => folder.delete(recursive: true));
    final String path = await store.saveDiagnosticPage(latest, folder: folder);
    expect(File(path).existsSync(), isTrue);
    expect(File(path).readAsStringSync(), isNot(contains('tester')));
  });

  test('page-level resume keeps the exact next page and never restarts',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final PageImportStore store = PageImportStore(library.settings);
    await store.save(PageImportProgress(
      page: 4,
      totalPages: 12,
      imported: 48,
      updatedAt: DateTime(2026, 3, 2, 10),
    ));

    final PageImportProgress saved = await store.load();
    expect(saved.started, isTrue);
    expect(saved.page, 4, reason: 'an interrupted import resumes at page 4');
    expect(saved.totalPages, 12);
    expect(saved.imported, 48);

    await store.save(PageImportProgress(
      page: 5,
      totalPages: 12,
      imported: 60,
      updatedAt: DateTime(2026, 3, 2, 10, 2),
    ));
    expect((await store.load()).page, 5);

    await store.clear();
    expect((await store.load()).started, isFalse);
  });

  test('test restore reports counts from a temporary copy and keeps my library',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      appVersion: '1.5.0-test',
    );
    await library.workDao.insertMany(<Work>[
      _bookmark('First Made-up Fic', '9201', 'Cozy Read'),
      _bookmark('Second Made-up Fic', '9202', 'Slow Burn'),
      _bookmark('Third Made-up Fic', '9203', 'Slow Burn'),
    ]);
    final BackupInfo backup = await backups.createBackup(note: 'Stage 8 test');
    await library.workDao
        .insert(_bookmark('Added After The Backup', '9204', 'Slow Burn'));
    expect(await library.workDao.totalCount(), 4);

    final TestRestoreResult result = await backups.testRestore(backup.path);
    expect(result.ok, isTrue, reason: result.problem ?? '');
    expect(result.workCount, 3);
    expect(result.tempDeleted, isTrue);
    expect(await library.workDao.totalCount(), 4,
        reason: 'the live library is not restored or changed');
  });

  test('a rollback record only matches the running version and a real backup',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final String backupPath =
        p.join(library.directory.path, 'before-update.ficbackup');
    await File(backupPath).writeAsString('made-up backup placeholder');
    final RollbackStore store = RollbackStore(library.settings);
    await store.saveLastInstall(InstallRecord(
      fromVersion: '1.4.0',
      toVersion: '1.5.0+18',
      backupPath: backupPath,
      at: DateTime(2026, 3, 2, 11),
    ));

    final InstallRecord? found =
        await rollbackForCurrentVersion(library.settings, '1.5.0');
    expect(found, isNotNull);
    expect(found!.fromVersion, '1.4.0');
    expect(await rollbackForCurrentVersion(library.settings, '1.6.0'), isNull);

    await store.clear();
    expect(await rollbackForCurrentVersion(library.settings, '1.5.0'), isNull);
  });

  test('local .ficsync transfer moves made-up fics to a second device',
      () async {
    final TestLibrary first = await TestLibrary.open();
    final TestLibrary second = await TestLibrary.open();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await first.workDao.insertMany(<Work>[
      _bookmark('Lantern Road', '9301', 'Cozy Read', note: 'Keep this note'),
      _bookmark('Harbor Lights', '9302', 'Slow Burn'),
    ]);

    SyncFileService serviceFor(TestLibrary library, String name) =>
        SyncFileService(
          database: library.database,
          workDao: library.workDao,
          backups: BackupService(
            database: library.database,
            settings: library.settings,
            defaultFolder: Directory(p.join(library.directory.path, 'backups')),
            appVersion: '1.5.0-test',
          ),
          rootFolder: library.directory.path,
          appVersion: '1.5.0-test',
          deviceName: name,
        );
    final SyncFileService sender = serviceFor(first, 'Made-up Laptop');
    final SyncFileService receiver = serviceFor(second, 'Made-up Phone');
    final Directory outbox =
        await Directory.systemTemp.createTemp('stage8_transfer_');
    addTearDown(() => outbox.delete(recursive: true));

    final SyncExportResult exported =
        await sender.export(into: Directory(p.join(outbox.path, 'out')));
    expect(File(exported.file.path).existsSync(), isTrue);
    expect(exported.workCount, 2);

    final SyncPlan plan = await receiver.preview(exported.file);
    expect(plan.newCount, 2);
    await receiver.apply(plan, makeBackup: true);
    final List<Work> received = await second.workDao.all();
    expect(received.map((Work w) => w.title).toSet(),
        <String>{'Lantern Road', 'Harbor Lights'});
    final Work note = (await second.workDao.findByAo3Id('9301'))!;
    expect(note.notes, 'Keep this note');
    expect(note.bookmarkTags.map((Tag t) => t.name), contains('Cozy Read'));

    // Importing the same local file again changes nothing.
    final SyncPlan again = await receiver.preview(exported.file);
    expect(again.isNothing, isTrue);
    expect(await second.workDao.totalCount(), 2);
  });
}
