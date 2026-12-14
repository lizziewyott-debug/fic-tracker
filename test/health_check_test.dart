/// Stage 11: the self-test reads the library, the backups and the AO3 gap.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/safety/health_check.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  test('every check passes on a healthy library', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 2));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    await backups.createBackup();

    final HealthReport report =
        await HealthCheck(database: library.database, backups: backups).run();

    expect(report.allGood, isTrue,
        reason:
            '${report.lines.map((HealthLine l) => '${l.title}: ${l.detail}')}');
    final List<String> titles =
        report.lines.map((HealthLine l) => l.title).toList();
    expect(titles, contains('Library contents'));
    expect(titles, contains('Backups'));
    expect(titles, contains('AO3 requests'));
    final HealthLine gap =
        report.lines.firstWhere((HealthLine l) => l.title == 'AO3 requests');
    expect(gap.detail.contains('10 seconds'), isTrue);
    expect(gap.state, CheckState.pass);
  });

  test('no backup yet is a warning, not a failure', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'empty-backups')),
    );

    final HealthReport report =
        await HealthCheck(database: library.database, backups: backups).run();

    final HealthLine line =
        report.lines.firstWhere((HealthLine l) => l.title == 'Backups');
    expect(line.state, CheckState.warn);
    expect(line.advice.isNotEmpty, isTrue);
    expect(report.allGood, isTrue);
  });
}
