/// The health check finds a problem and offers a small, safe fix.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_locations.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/safety/health_check.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

Future<HealthReport> runCheck(TestLibrary library, BackupService backups) =>
    HealthCheck(database: library.database, backups: backups).run();

HealthLine line(HealthReport report, String start) =>
    report.lines.firstWhere((HealthLine l) => l.title.startsWith(start));

void main() {
  test('a missing backup place is a failure with a fix that deletes no file',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 41));

    final Directory device =
        Directory(p.join(library.directory.path, 'backups'));
    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    final BackupLocation gone = await places.add(
      name: 'Old Drive folder',
      kind: BackupPlace.folder,
      path: p.join(library.directory.path, 'no-longer-here'),
    );
    // An older backup in another place must survive the fix.
    final File keep = File(p.join(library.directory.path, 'keep.ficbackup'));
    await keep.writeAsString('older backup');

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
    );

    final HealthReport report = await runCheck(library, backups);
    final HealthLine bad = line(report, 'Backup place: Old Drive folder');
    expect(bad.state, CheckState.fail);
    expect(bad.advice, isNotEmpty);
    expect(bad.fix, isNotNull);
    expect(bad.fix!.preview, contains('No backup file is deleted'));

    final HealthFixResult result = await HealthFixer(
      database: library.database,
      backups: backups,
      works: library.workDao,
    ).apply(bad.fix!);

    expect(result.changed, isTrue);
    expect(result.message, contains('No backup file was deleted'));
    final List<BackupLocation> after = await places.load();
    expect(
      after.any((BackupLocation place) => place.id == gone.id),
      isFalse,
    );
    expect(keep.existsSync(), isTrue);
  });

  test('a broken link is rebuilt from the AO3 number and keeps other data',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao.insert(
      SampleData.generate(1, randomSeed: 42).first,
    );
    final int before = await library.workDao.totalCount();
    await library.workDao.updateFields(id, <String, Object?>{
      'work_url': 'http://a broken link',
      'notes': 'my private note',
      'bookmark_id': '9001',
    });

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );

    final HealthReport report = await runCheck(library, backups);
    final HealthLine bad = line(report, 'Fic links');
    expect(bad.state, CheckState.warn);
    expect(bad.fix, isNotNull);

    final HealthFixResult result = await HealthFixer(
      database: library.database,
      backups: backups,
      works: library.workDao,
    ).apply(bad.fix!);
    expect(result.changed, isTrue);

    final work = await library.workDao.findById(id);
    expect(work!.workUrl, startsWith('https://archiveofourown.org/works/'));
    expect(work.notes, 'my private note');
    expect(work.bookmarkId, '9001');
    expect(await library.workDao.totalCount(), before);
  });

  test('an odd tag name is tidied and two tags that match become one',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int workId = await library.workDao.insert(
      SampleData.generate(1, randomSeed: 43).first,
    );

    Future<int> addTag(String name) async {
      return library.database.db.insert('tags', <String, Object?>{
        'name': name,
        'kind': 'additional',
      });
    }

    final int plain = await addTag('fluff');
    final int spaced = await addTag('fluff ');
    for (final int tagId in <int>[plain, spaced]) {
      await library.database.db.insert('work_tags', <String, Object?>{
        'work_id': workId,
        'tag_id': tagId,
        'position': 0,
      });
    }

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );

    final HealthReport report = await runCheck(library, backups);
    final HealthLine bad = line(report, 'Tag names');
    expect(bad.state, CheckState.warn);

    final HealthFixResult result = await HealthFixer(
      database: library.database,
      backups: backups,
      works: library.workDao,
    ).apply(bad.fix!);
    expect(result.changed, isTrue);

    final List<Map<String, Object?>> tags = await library.database.db.query(
      'tags',
      where: 'name = ? OR name = ?',
      whereArgs: <Object?>['fluff', 'fluff '],
    );
    expect(tags.length, 1);
    expect(tags.first['name'], 'fluff');

    final List<Map<String, Object?>> keptLink = await library.database.db.query(
      'work_tags',
      where: 'work_id = ? AND tag_id = ?',
      whereArgs: <Object?>[workId, tags.first['id']],
    );
    expect(keptLink.length, 1, reason: 'the fic keeps the tag');

    final List<Map<String, Object?>> goneLink = await library.database.db.query(
      'work_tags',
      where: 'tag_id = ?',
      whereArgs: <Object?>[spaced],
    );
    expect(goneLink.isEmpty, isTrue, reason: 'the duplicate tag is gone');
  });

  test('a scheduled backup goes to every turned-on place', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 44));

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
    );

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: device,
      locations: places,
    );
    await backups.setSchedule(every: BackupFrequency.daily);
    await library.settings.write(
      SettingsKeys.lastBackupAt,
      DateTime.now()
          .subtract(const Duration(days: 3))
          .toUtc()
          .toIso8601String(),
    );

    final BackupRun? run = await backups.runScheduledIfDue();
    expect(run, isNotNull);
    expect(run!.device.isVerified, isTrue);
    expect(run.allGood, isTrue);

    final List<String> cloudFiles = cloud
        .listSync()
        .whereType<File>()
        .map((File file) => p.basename(file.path))
        .where((String name) => name.endsWith(BackupService.fileSuffix))
        .toList();
    expect(cloudFiles.length, 1);

    // The schedule is not due twice in a row.
    expect(await backups.runScheduledIfDue(), isNull);
  });
}
