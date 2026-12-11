/// Backup tests: make, check, restore, refuse a damaged file.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  test('a backup is written, checked and holds every work', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(25, randomSeed: 4));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );

    final BackupInfo info = await backups.createBackup();
    expect(File(info.path).existsSync(), isTrue);
    expect(info.path.endsWith(BackupService.fileSuffix), isTrue);
    expect(info.isVerified, isTrue, reason: info.note ?? '');
    expect(info.workCount, 25);

    final BackupInfo checked = await backups.verify(info.path);
    expect(checked.isVerified, isTrue, reason: checked.note ?? '');

    final List<BackupInfo> listed = await backups.listBackups();
    expect(listed.length, 1);
    expect(p.basename(listed.first.path), p.basename(info.path));
  });

  test('a damaged backup is refused and nothing is half-restored', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(6, randomSeed: 8));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    final BackupInfo info = await backups.createBackup();

    final File damaged =
        await File(info.path).copy('${info.path}.damaged.ficbackup');
    final List<int> bytes = await damaged.readAsBytes();
    await damaged.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2),
        flush: true);

    final BackupInfo check = await backups.verify(damaged.path);
    expect(check.isVerified, isFalse);
    expect(check.note, isNotNull);

    await expectLater(
      backups.restore(damaged.path),
      throwsA(isA<BackupException>()),
    );

    final int after = await library.workDao.totalCount();
    expect(after, 6, reason: 'the library must not change');
  });

  test('restore puts back the exact earlier library', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);

    await library.workDao.insertMany(SampleData.generate(5, randomSeed: 1));
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    final BackupInfo info = await backups.createBackup();
    expect(info.workCount, 5);

    // Two works added after the backup. Their ids do not clash.
    final List<Work> extra = SampleData.generate(7, randomSeed: 1).sublist(5);
    await library.workDao.insertMany(extra);
    expect(await library.workDao.totalCount(), 7);

    await backups.restore(info.path);
    expect(await library.workDao.totalCount(), 5,
        reason: 'restore is a full swap');

    // A second auto copy was made before the restore, so no data is lost.
    final List<BackupInfo> all = await backups.listBackups();
    expect(all.length, greaterThanOrEqualTo(2));
  });
}
