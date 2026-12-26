/// Stage 7: test restore checks a backup in a temporary copy and never touches
/// the live library.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late BackupService backups;

  setUp(() async {
    library = await TestLibrary.open();
    backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      appVersion: '1.5.0-test',
    );
  });

  tearDown(() => library.dispose());

  test(
      'test restore reports counts and integrity, and leaves the library '
      'alone', () async {
    await library.workDao.insertMany(SampleData.generate(20, randomSeed: 5));
    final BackupInfo backup = await backups.createBackup(note: 'Test copy');
    await library.workDao.insert(const Work(
      ao3Id: 'after-backup',
      title: 'Added After The Backup',
    ));
    expect(await library.workDao.totalCount(), 21);

    final TestRestoreResult result = await backups.testRestore(backup.path);

    expect(result.ok, isTrue, reason: result.problem ?? '');
    expect(result.workCount, 20);
    expect(result.tagCount, greaterThan(0));
    expect(result.authorCount, greaterThan(0));
    expect(result.shelfCount, greaterThanOrEqualTo(0));
    expect(result.settingsCount, greaterThanOrEqualTo(0));
    expect(result.integrity.toLowerCase(), 'ok');
    expect(result.tempDeleted, isTrue);
    expect(result.problem, isNull);
    expect(await library.workDao.totalCount(), 21,
        reason: 'the real library must not be restored or changed');
  });

  test('a damaged file fails the test restore with plain words', () async {
    final BackupInfo backup = await backups.createBackup();
    final File file = File(backup.path);
    await file.writeAsString('this is not a backup file');

    final TestRestoreResult result = await backups.testRestore(backup.path);

    expect(result.ok, isFalse);
    expect(result.tempDeleted, isFalse,
        reason: 'no temporary copy is made when the file cannot be read');
    expect(result.problem, isNotNull);
    final String lower = result.problem!.toLowerCase();
    expect(lower, isNot(contains('exception')));
    expect(lower, isNot(contains('sqlite')));
    expect(lower, isNot(contains('errno')));
  });

  test('a missing file fails the test restore without a crash', () async {
    final TestRestoreResult result = await backups
        .testRestore(p.join(library.directory.path, 'not-there.ficbackup'));
    expect(result.ok, isFalse);
    expect(result.problem, isNotNull);
    expect(result.problem!.toLowerCase(), isNot(contains('exception')));
  });

  test('an encrypted backup needs its password to be tested', () async {
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 8));
    final BackupInfo backup = await backups.createBackup(
      password: 'correct horse battery',
      note: 'Locked copy',
    );

    final TestRestoreResult locked = await backups.testRestore(backup.path);
    expect(locked.ok, isFalse);
    expect(locked.problem, isNotNull);

    final TestRestoreResult opened = await backups.testRestore(backup.path,
        password: 'correct horse battery');
    expect(opened.ok, isTrue, reason: opened.problem ?? '');
    expect(opened.workCount, 3);
    expect(opened.tempDeleted, isTrue);
    expect(await library.workDao.totalCount(), 3);
  });
}
