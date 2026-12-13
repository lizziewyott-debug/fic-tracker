/// A .ficsync file can be locked. The other device asks for the password, and
/// nothing is read before the password is right.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_crypto.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/ficsync/sync_service.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late BackupService backups;
  late SyncFileService service;

  setUp(() async {
    library = await TestLibrary.open();
    await library.workDao.insertMany(SampleData.generate(4, randomSeed: 51));
    backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      appVersion: '1.2.0-test',
    );
    service = SyncFileService(
      database: library.database,
      workDao: library.workDao,
      backups: backups,
      rootFolder: library.directory.path,
      appVersion: '1.2.0-test',
      deviceName: 'Test PC',
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  test('a locked sync file is refused without the password, then opens',
      () async {
    const String password = 'a good long password';
    final SyncExportResult result = await service.export(password: password);
    expect(result.workCount, 4);
    expect(looksEncrypted(await result.file.readAsBytes()), isTrue);

    await expectLater(
      service.preview(result.file),
      throwsA(isA<SyncFilePasswordRequired>()),
    );

    await expectLater(
      service.preview(result.file, password: 'the wrong password'),
      throwsA(isA<SyncFilePasswordWrong>()),
    );

    final SyncPlan plan =
        await service.preview(result.file, password: password);
    expect(plan.isNothing, isTrue,
        reason: 'the same library has nothing to merge');
    expect(plan.deviceName, 'Test PC');
  });

  test('an unlocked file still opens, and a empty password means unlocked',
      () async {
    final SyncExportResult result = await service.export();
    expect(looksEncrypted(await result.file.readAsBytes()), isFalse);

    final SyncPlan plan = await service.preview(result.file);
    expect(plan.isNothing, isTrue);

    final File again = await const SyncArchiveCodec().write(
      SyncFile(
        createdAt: DateTime.now(),
        deviceId: 'device',
        deviceName: 'Test PC',
        appVersion: '1.2.0-test',
        works: const <SyncWork>[],
      ),
      File(p.join(library.directory.path, 'empty.ficsync')),
      password: '',
    );
    expect(
      looksEncrypted(await again.readAsBytes()),
      isFalse,
      reason: 'an empty password must not lock a file with no password',
    );
  });
}
