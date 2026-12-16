/// Tests for the `.ficsync` file and its merge rules. No network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/ficsync/sync_merge.dart';
import 'package:fic_tracker/core/ficsync/sync_service.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

SyncWork asFile(Work work) => SyncWork(
      syncId: work.syncId ?? 'sync-1',
      map: work.toMap(),
      tags: work.tags,
      authors: work.authors,
    );

Work baseWork({
  String title = 'A Test Work',
  String? notes,
  DateTime? updatedAt,
  Set<String> overrides = const <String>{},
}) {
  return Work(
    ao3Id: '101',
    syncId: 'sync-1',
    title: title,
    notes: notes,
    wordCount: 1000,
    readingStatus: ReadingStatus.reading,
    currentChapter: 3,
    updatedAt: updatedAt ?? DateTime(2026, 1, 1),
    createdAt: DateTime(2026, 1, 1),
    localOverrides: overrides,
    tags: const <Tag>[
      Tag(name: 'Some Fandom', kind: TagKind.fandom, position: 0),
      Tag(name: 'comfort read', kind: TagKind.bookmark, position: 1),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the merge rules', () {
    const SyncMerger merger = SyncMerger();

    test('the newer change wins, and text is listed as a conflict', () {
      final Work mine =
          baseWork(title: 'Mine', updatedAt: DateTime(2026, 2, 1));
      final SyncWork theirs = asFile(
        baseWork(title: 'Theirs', updatedAt: DateTime(2026, 3, 1)),
      );

      final WorkMerge merge = merger.merge(theirs: theirs, mine: mine);

      expect(merge.build().title, 'Theirs');
      expect(
          merge.conflicts.map((FieldConflict c) => c.field), contains('title'));
      expect(merge.buildKeepingMine().title, 'Mine');
    });

    test('a change only on the other device is taken', () {
      final Work mine = baseWork(title: 'Old', updatedAt: DateTime(2026, 1, 1));
      final SyncWork base = asFile(baseWork(title: 'Old'));
      final SyncWork theirs = asFile(
        baseWork(title: 'New from my phone', updatedAt: DateTime(2026, 2, 1)),
      );

      final WorkMerge merge =
          merger.merge(theirs: theirs, mine: mine, base: base);

      expect(merge.build().title, 'New from my phone');
      expect(merge.conflicts, isEmpty,
          reason: 'only one device changed it, so there is nothing to ask');
    });

    test('a deleted note stays deleted', () {
      final Work mine =
          baseWork(notes: 'my words', updatedAt: DateTime(2026, 1, 1));
      final SyncWork base = asFile(baseWork(notes: 'my words'));
      final SyncWork theirs = asFile(
        baseWork(notes: null, updatedAt: DateTime(2026, 2, 1)),
      );

      final WorkMerge merge =
          merger.merge(theirs: theirs, mine: mine, base: base);

      expect(merge.build().notes, isNull,
          reason: 'the other device emptied the note, so the merge keeps that');
    });

    test('a field I corrected by hand stays mine', () {
      final Work mine = baseWork(
        title: 'My own title',
        updatedAt: DateTime(2026, 1, 1),
        overrides: <String>{'title'},
      );
      final SyncWork theirs = asFile(
        baseWork(title: 'AO3 title', updatedAt: DateTime(2026, 5, 1)),
      );

      final WorkMerge merge = merger.merge(theirs: theirs, mine: mine);

      expect(merge.build().title, 'My own title');
      expect(merge.conflicts, isEmpty);
    });

    test('a work the other device has is new here', () {
      final SyncWork theirs = asFile(baseWork(title: 'Only on my phone'));

      final WorkMerge merge = merger.merge(theirs: theirs);

      expect(merge.isNew, isTrue);
      expect(merge.build().title, 'Only on my phone');
    });

    test('keep mine keeps my bookmark tags too', () {
      final Work mine = baseWork().copyWith(
        updatedAt: DateTime(2026, 2, 1),
        tags: const <Tag>[
          Tag(name: 'Some Fandom', kind: TagKind.fandom, position: 0),
          Tag(name: 'my bookmark tag', kind: TagKind.bookmark, position: 1),
        ],
      );
      final Work theirsWork = baseWork().copyWith(
        updatedAt: DateTime(2026, 3, 1),
        tags: const <Tag>[
          Tag(name: 'Some Fandom', kind: TagKind.fandom, position: 0),
          Tag(name: 'their bookmark tag', kind: TagKind.bookmark, position: 1),
        ],
      );
      final WorkMerge merge = merger.merge(
        theirs: asFile(theirsWork),
        mine: mine,
      );

      expect(merge.conflicts.map((FieldConflict c) => c.field),
          contains('bookmark_tags'));
      expect(merge.build().bookmarkTags.map((Tag t) => t.name),
          <String>['their bookmark tag']);
      final Work kept = merge.buildKeepingMine();
      expect(kept.bookmarkTags.map((Tag t) => t.name),
          <String>['my bookmark tag']);
      expect(
          kept.tags
              .where((Tag t) => t.kind == TagKind.fandom)
              .map((Tag t) => t.name),
          <String>['Some Fandom']);
    });
  });

  group('the file on disk', () {
    late TestLibrary library;
    late Directory tempDir;
    late SyncFileService service;

    setUp(() async {
      library = await TestLibrary.open();
      tempDir = await Directory.systemTemp.createTemp('fic_sync_');
      service = SyncFileService(
        database: library.database,
        workDao: library.workDao,
        backups: BackupService(
          database: library.database,
          settings: library.settings,
          defaultFolder: Directory(p.join(tempDir.path, 'backups')),
        ),
        rootFolder: tempDir.path,
        appVersion: '0.6.0-test',
        deviceName: 'Test PC',
      );
    });

    tearDown(() async {
      await library.dispose();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<void> addWorks() async {
      await library.workDao.insert(baseWork(title: 'First Work'));
      await library.workDao.insert(
        baseWork(title: 'Second Work', notes: 'Read on the train.')
            .copyWith(ao3Id: '102', syncId: 'sync-2'),
      );
    }

    test('a file carries the works and no device paths or secrets', () async {
      await addWorks();
      await library.settings.write('backup.folder', '/home/me/backups');
      await library.settings.write('theme.mode', 'dark');

      final SyncExportResult result =
          await service.export(into: Directory(tempDir.path));

      expect(result.workCount, 2);
      final Archive archive =
          ZipDecoder().decodeBytes(await result.file.readAsBytes());
      final ArchiveFile json = archive.files
          .firstWhere((ArchiveFile file) => file.name == kSyncJsonName);
      final String text = utf8.decode(json.content as List<int>);
      expect(text.contains('"kind": "ficsync"'), isTrue);
      expect(text.contains('file_path'), isFalse,
          reason: 'a device path must never travel');
      expect(text.contains('backup.folder'), isFalse);
      expect(text.contains('/home/me'), isFalse);
      expect(text.contains('testPC'), isFalse);
    });

    test('a second device gets every work, and a second import changes nothing',
        () async {
      await addWorks();
      final SyncExportResult result =
          await service.export(into: Directory(tempDir.path));

      final TestLibrary other = await TestLibrary.open();
      addTearDown(other.dispose);
      final SyncFileService otherService = SyncFileService(
        database: other.database,
        workDao: other.workDao,
        backups: BackupService(
          database: other.database,
          settings: other.settings,
          defaultFolder: Directory(p.join(tempDir.path, 'backups2')),
        ),
        rootFolder: tempDir.path,
        appVersion: '0.6.0-test',
        deviceName: 'Other PC',
      );

      final SyncPlan first = await otherService.preview(result.file);
      expect(first.newCount, 2);
      await otherService.apply(first, makeBackup: false);
      expect(await other.workDao.all(), hasLength(2));

      final SyncPlan second = await otherService.preview(result.file);
      expect(second.isNothing, isTrue,
          reason: 'importing the same file twice must change nothing');
    });

    test('the works of two devices both arrive, and the newer note wins',
        () async {
      await addWorks();
      final SyncExportResult result =
          await service.export(into: Directory(tempDir.path));

      final TestLibrary other = await TestLibrary.open();
      addTearDown(other.dispose);
      final SyncFileService otherService = SyncFileService(
        database: other.database,
        workDao: other.workDao,
        backups: BackupService(
          database: other.database,
          settings: other.settings,
          defaultFolder: Directory(p.join(tempDir.path, 'backups2')),
        ),
        rootFolder: tempDir.path,
        appVersion: '0.6.0-test',
        deviceName: 'Other PC',
      );
      await otherService.apply(await otherService.preview(result.file),
          makeBackup: false);

      // The other device writes a note that is newer than the one in the file.
      final Work onOther = (await other.workDao.findByAo3Id('102'))!;
      await other.workDao.update(onOther.copyWith(
        notes: 'A newer note from my phone',
        updatedAt: DateTime(2027, 1, 1),
      ));
      final SyncExportResult back = await otherService.export(
          into: Directory(p.join(tempDir.path, 'back')));

      await service.apply(await service.preview(back.file), makeBackup: false);

      final Work merged = (await library.workDao.findByAo3Id('102'))!;
      expect(merged.notes, 'A newer note from my phone');
    });

    test('keep mine on a sync file keeps my conflicting bookmark tags',
        () async {
      await library.workDao.insert(baseWork(title: 'Bookmark Tag Work'));
      final SyncExportResult first =
          await service.export(into: Directory(tempDir.path));

      final TestLibrary other = await TestLibrary.open();
      addTearDown(other.dispose);
      final SyncFileService otherService = SyncFileService(
        database: other.database,
        workDao: other.workDao,
        backups: BackupService(
          database: other.database,
          settings: other.settings,
          defaultFolder: Directory(p.join(tempDir.path, 'backups2')),
        ),
        rootFolder: tempDir.path,
        appVersion: '0.6.0-test',
        deviceName: 'Other PC',
      );
      await otherService.apply(await otherService.preview(first.file),
          makeBackup: false);

      // Both devices change my bookmark tags; the other one is newer.
      final Work local = (await library.workDao.findByAo3Id('101'))!;
      await library.workDao.update(local.copyWith(
        updatedAt: DateTime(2026, 2, 1),
        tags: const <Tag>[
          Tag(name: 'Some Fandom', kind: TagKind.fandom, position: 0),
          Tag(name: 'my bookmark tag', kind: TagKind.bookmark, position: 1),
        ],
      ));
      final Work onOther = (await other.workDao.findByAo3Id('101'))!;
      await other.workDao.update(onOther.copyWith(
        updatedAt: DateTime(2026, 3, 1),
        tags: const <Tag>[
          Tag(name: 'Some Fandom', kind: TagKind.fandom, position: 0),
          Tag(name: 'their bookmark tag', kind: TagKind.bookmark, position: 1),
        ],
      ));
      final SyncExportResult back = await otherService.export(
          into: Directory(p.join(tempDir.path, 'back')));
      final SyncPlan plan = await service.preview(back.file);
      expect(plan.conflicts.map((FieldConflict c) => c.field),
          contains('bookmark_tags'));

      await service.apply(plan, keepMine: true, makeBackup: false);

      final Work saved = (await library.workDao.findByAo3Id('101'))!;
      expect(saved.bookmarkTags.map((Tag t) => t.name),
          <String>['my bookmark tag']);
    });

    test('a damaged file is refused and nothing changes', () async {
      await addWorks();
      final File broken = File(p.join(tempDir.path, 'broken.ficsync'));
      await broken.writeAsString('this is not a sync file');

      await expectLater(
        service.preview(broken),
        throwsA(isA<SyncFileException>()),
      );
      expect(await library.workDao.all(), hasLength(2));
    });

    test('a file from a newer app is refused whole', () async {
      final File newer = File(p.join(tempDir.path, 'newer.ficsync'));
      final Archive archive = Archive();
      final List<int> body = utf8.encode(jsonEncode(<String, Object?>{
        'kind': kSyncKind,
        'version': kSyncVersion + 1,
        'works': <Object?>[],
      }));
      archive.addFile(ArchiveFile(kSyncJsonName, body.length, body));
      await newer.writeAsBytes(ZipEncoder().encode(archive)!);

      await expectLater(
        service.preview(newer),
        throwsA(isA<SyncFileException>()),
      );
    });

    test('the folder keeps only the newest five exports', () async {
      await addWorks();
      final Directory folder = Directory(p.join(tempDir.path, 'many'));
      await folder.create(recursive: true);
      for (int i = 0; i < 7; i++) {
        final File old = File(
          p.join(folder.path, 'fic-tracker-old-2026010${i + 1}-000000.ficsync'),
        );
        await old.writeAsString('x');
        // Make the age real, so the newest five are the ones kept.
        await old.setLastModified(DateTime(2026, 1, i + 1));
      }

      await service.export(into: folder);

      final List<File> ours = folder
          .listSync()
          .whereType<File>()
          .where((File file) => isSyncFileName(file.path))
          .toList();
      expect(ours.length, lessThanOrEqualTo(5));
    });
  });
}
