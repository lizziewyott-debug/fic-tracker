/// Saving one backup to more than one place: a folder, an unavailable place,
/// a half-saved copy, keeping a number per place, and a later retry.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fic_tracker/core/backup/backup_locations.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// Reads back a cut-off copy, to describe a half-saved cloud file.
class _CutCopyIO extends FileBackupPlaceIO {
  _CutCopyIO(Directory folder) : super(deviceFolder: folder);

  @override
  Future<Uint8List?> read(BackupLocation location, String fileName) async {
    final Uint8List? bytes = await super.read(location, fileName);
    if (bytes == null) {
      return null;
    }
    return Uint8List.sublistView(bytes, 0, bytes.length ~/ 2);
  }
}

void main() {
  test('a backup reaches the device and every turned-on folder', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(5, randomSeed: 21));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    final Directory drive = Directory(p.join(library.directory.path, 'Drive'));
    final Directory dropbox =
        Directory(p.join(library.directory.path, 'Dropbox'));
    await drive.create(recursive: true);
    await dropbox.create(recursive: true);

    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    await places.add(
      name: 'Google Drive',
      kind: BackupPlace.folder,
      path: drive.path,
    );
    await places.add(
      name: 'Dropbox',
      kind: BackupPlace.folder,
      path: dropbox.path,
    );

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
      appVersion: '1.2.0-test',
    );

    final BackupRun run = await backups.backUpEverywhere();
    expect(run.device.isVerified, isTrue, reason: run.device.note ?? '');
    expect(run.allGood, isTrue,
        reason: run.places.map((BackupSavedTo p) => p.error).join('; '));
    expect(run.places.map((BackupSavedTo p) => p.locationName),
        containsAll(<String>['Google Drive', 'Dropbox']));

    final String name = run.device.fileName;
    expect(File(p.join(drive.path, name)).existsSync(), isTrue);
    expect(File(p.join(dropbox.path, name)).existsSync(), isTrue);

    // The copy is the same file, and it passes the same check.
    expect(await File(p.join(drive.path, name)).length(),
        await File(run.device.path).length());
    final BackupInfo checked = await backups.verify(p.join(drive.path, name));
    expect(checked.isVerified, isTrue, reason: checked.note ?? '');

    final List<BackupLocation> saved = await places.load();
    for (final BackupLocation place in saved.skip(1)) {
      expect(place.lastSuccessAt, isNotNull);
      expect(place.failures, 0);
    }
  });

  test('a missing place fails alone and keeps the device copy', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 22));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    // This path is a file, so it cannot be a folder.
    final File notAFolder = File(p.join(library.directory.path, 'blocked'));
    await notAFolder.writeAsString('a file, not a folder');

    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    final BackupLocation broken = await places.add(
      name: 'Old folder',
      kind: BackupPlace.folder,
      path: notAFolder.path,
    );

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
    );

    final BackupRun run = await backups.backUpEverywhere();
    expect(run.device.isVerified, isTrue);
    expect(run.failed.length, 1);
    expect(run.failed.first.locationId, broken.id);
    expect(File(run.device.path).existsSync(), isTrue);

    final List<BackupLocation> saved = await places.load();
    final BackupLocation place =
        saved.firstWhere((BackupLocation p) => p.id == broken.id);
    expect(place.failures, 1);
    expect(place.lastError, isNotNull);
    expect(place.lastSuccessAt, isNull);
  });

  test('a half-saved copy is refused and no older backup is removed', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 23));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    final Directory cloud =
        Directory(p.join(library.directory.path, 'OneDrive'));
    await cloud.create(recursive: true);
    final File old =
        File(p.join(cloud.path, 'fic-tracker-20250101-000000-000.ficbackup'));
    await old.writeAsBytes(<int>[1, 2, 3]);

    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    final BackupLocation place = await places.add(
      name: 'OneDrive',
      kind: BackupPlace.folder,
      path: cloud.path,
      keepCount: 1,
    );

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
      placeIO: _CutCopyIO(device),
    );

    final BackupRun run = await backups.backUpEverywhere();
    expect(run.device.isVerified, isTrue);
    expect(run.failed.length, 1);
    expect(run.failed.first.error, contains('size'));

    expect(old.existsSync(), isTrue,
        reason: 'an older backup stays until the new one is confirmed');
    final List<BackupLocation> saved = await places.load();
    expect(
      saved.firstWhere((BackupLocation p) => p.id == place.id).failures,
      1,
    );
  });

  test('each place keeps its own number of backups', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 24));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    final Directory cloud = Directory(p.join(library.directory.path, 'Drive'));
    await cloud.create(recursive: true);

    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    await places.add(
      name: 'Drive',
      kind: BackupPlace.folder,
      path: cloud.path,
      keepCount: 2,
    );

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
    );

    for (int i = 0; i < 3; i++) {
      final BackupRun run = await backups.backUpEverywhere(note: 'run $i');
      expect(run.allGood, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final List<String> cloudFiles = cloud
        .listSync()
        .whereType<File>()
        .map((File file) => p.basename(file.path))
        .where((String name) => name.endsWith(BackupService.fileSuffix))
        .toList();
    expect(cloudFiles.length, 2, reason: 'the folder keeps two backups');
    expect(
      cloudFiles.every((String name) => name.startsWith('fic-tracker-')),
      isTrue,
    );
  });

  test('a failed place is tried again from the newest device backup', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 25));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    final Directory cloud = Directory(p.join(library.directory.path, 'Drive'));

    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    final BackupLocation place = await places.add(
      name: 'Drive',
      kind: BackupPlace.folder,
      path: cloud.path,
    );
    await places.markFailure(place.id, 'offline', DateTime.now());

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
    );
    final BackupInfo first = await backups.createBackup();
    expect(first.isVerified, isTrue);

    await cloud.create(recursive: true);
    final List<BackupSavedTo> results = await backups.retryFailedPlaces();
    expect(results.length, 1);
    expect(results.first.ok, isTrue, reason: results.first.error ?? '');
    expect(
      File(p.join(cloud.path, first.fileName)).existsSync(),
      isTrue,
    );
    final List<BackupLocation> saved = await places.load();
    expect(
      saved.firstWhere((BackupLocation p) => p.id == place.id).failures,
      0,
    );
  });

  test('a backup from a newer app is refused before anything changes',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 26));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    final BackupInfo info = await backups.createBackup();

    // Rewrite the manifest as a file from a newer app.
    final Archive archive =
        ZipDecoder().decodeBytes(await File(info.path).readAsBytes());
    final ArchiveFile manifest = archive.findFile('manifest.json')!;
    final Map<String, Object?> json = <String, Object?>{
      ...(jsonDecode(utf8.decode(manifest.content as List<int>))
          as Map<String, Object?>),
      'formatVersion': 99,
    };
    final List<int> bytes = utf8.encode(jsonEncode(json));
    final Archive changed = Archive();
    changed.addFile(ArchiveFile('manifest.json', bytes.length, bytes));
    final ArchiveFile db = archive.findFile('database.sqlite')!;
    final List<int> dbBytes = db.content as List<int>;
    changed.addFile(ArchiveFile('database.sqlite', dbBytes.length, dbBytes));
    final File newer = File(p.join(library.directory.path, 'newer.ficbackup'));
    await newer.writeAsBytes(ZipEncoder().encode(changed)!, flush: true);

    final BackupPreview preview = await backups.preview(newer.path);
    expect(preview.canRestore, isFalse);
    expect(preview.problem, contains('newer'));

    await expectLater(
      backups.restore(newer.path),
      throwsA(isA<BackupException>()),
    );
    expect(await library.workDao.totalCount(), 2);
  });
}
