/// Measures start-up and memory with made-up fics in a temporary space.
///
/// Nothing here reads or changes the real library. The check makes its own
/// 10,000 sample fics, measures how long the library takes to open and show
/// its first page, records memory use, and deletes the temporary copy.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../models/work_query.dart';
import '../seed/sample_data.dart';

/// What one performance run measured.
class PerformanceResult {
  const PerformanceResult({
    required this.ficCount,
    required this.openMs,
    required this.firstPageMs,
    required this.countMs,
    required this.allMs,
    required this.rssBeforeBytes,
    required this.rssAfterBytes,
    required this.tempDeleted,
  });

  final int ficCount;
  final int openMs;
  final int firstPageMs;
  final int countMs;
  final int allMs;
  final int rssBeforeBytes;
  final int rssAfterBytes;
  final bool tempDeleted;

  int get rssDeltaBytes => rssAfterBytes - rssBeforeBytes;

  /// Generous limits for a slow phone: open and first page under two seconds.
  bool get startupFast => openMs < 2000 && firstPageMs < 2000;

  /// The temporary library should not grow memory by more than 256 MB.
  bool get memoryStable => rssDeltaBytes < 256 * 1024 * 1024;
}

Future<PerformanceResult> runPerformanceCheck({
  int ficCount = 10000,
  int randomSeed = 77,
}) async {
  final Directory temp = await Directory.systemTemp.createTemp('fic_perf_');
  bool deleted = false;
  try {
    final String dbPath = p.join(temp.path, 'library.sqlite');
    final AppDatabase database = AppDatabase(
      filePath: dbPath,
      factory: AppDatabase.defaultFactory(),
    );
    await database.open();
    final WorkDao works = WorkDao.fromAppDatabase(database);
    await works.insertMany(
      SampleData.generate(ficCount, randomSeed: randomSeed),
    );
    await database.close();

    final int rssBefore = ProcessInfo.currentRss;
    final Stopwatch openWatch = Stopwatch()..start();
    await database.open();
    openWatch.stop();

    final Stopwatch pageWatch = Stopwatch()..start();
    await works.list(const WorkQuery(limit: 50));
    pageWatch.stop();

    final Stopwatch countWatch = Stopwatch()..start();
    await works.count(const WorkQuery());
    countWatch.stop();

    final Stopwatch allWatch = Stopwatch()..start();
    await works.all();
    allWatch.stop();
    final int rssAfter = ProcessInfo.currentRss;
    await database.close();

    try {
      await temp.delete(recursive: true);
      deleted = !temp.existsSync();
    } on Object {
      deleted = false;
    }
    return PerformanceResult(
      ficCount: ficCount,
      openMs: openWatch.elapsedMilliseconds,
      firstPageMs: pageWatch.elapsedMilliseconds,
      countMs: countWatch.elapsedMilliseconds,
      allMs: allWatch.elapsedMilliseconds,
      rssBeforeBytes: rssBefore,
      rssAfterBytes: rssAfter,
      tempDeleted: deleted,
    );
  } finally {
    if (temp.existsSync()) {
      try {
        await temp.delete(recursive: true);
      } on Object {
        // The system cleans its own temporary folder later.
      }
    }
  }
}
