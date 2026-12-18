/// Removing sample and test fics, and undoing an import batch.
///
/// This is the only place the app moves a real library fic out of view, and it
/// does so only in two narrow cases:
/// - a fic whose source is sample or test data, chosen by me from a preview;
/// - a fic that a chosen import batch added, chosen by me from a preview.
///
/// Nothing is erased. A removed fic goes to the existing trash, keeps its row,
/// and can be put back with [restoreTrash]. AO3 is never changed. Existing
/// fics with no source are treated as real and are never offered by
/// [previewSamples] or removed by [removeWorks].
library;

import 'package:sqflite/sqflite.dart';

import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/work.dart';
import '../safety/activity_log.dart';
import '../seed/sample_data.dart';

/// One backup call before a removal. It returns true only when the backup
/// passed its check. The owner connects this to BackupService.
typedef RemovalBackup = Future<bool> Function(String note);

class SampleRemovalService {
  SampleRemovalService({
    required Database database,
    required WorkDao workDao,
    required RemovalBackup backup,
    ActivityLog? activityLog,
  })  : _db = database,
        _workDao = workDao,
        _backup = backup,
        _activityLog = activityLog;

  final Database _db;
  final WorkDao _workDao;
  final RemovalBackup _backup;
  final ActivityLog? _activityLog;

  static final RegExp _sampleId = RegExp(
    r'^(?:sample|demo|test|fake)[-_ ]?\d',
    caseSensitive: false,
  );
  static final RegExp _fakeAuthorWord = RegExp(
    r'^(?:test|sample|demo|fake|made[- ]?up)(?:$|[_ \-])',
    caseSensitive: false,
  );

  // --------------------------------------------------------------- batches

  /// Starts a new import batch and returns its id.
  Future<int> startBatch({
    required String source,
    String? label,
    DateTime? startedAt,
  }) {
    final DateTime at = startedAt ?? DateTime.now();
    return _db.insert('import_batches', <String, Object?>{
      'started_at': at.toUtc().millisecondsSinceEpoch,
      'source': source,
      'label': label,
      'total': 0,
    });
  }

  /// Marks a batch finished. [total] is stored when given; otherwise it is the
  /// number of works that carry this batch id.
  Future<void> finishBatch(int batchId, {int? total}) async {
    final int counted = total ?? await countBatchWorks(batchId);
    await _db.update(
      'import_batches',
      <String, Object?>{
        'finished_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'total': counted,
      },
      where: 'id = ?',
      whereArgs: <Object?>[batchId],
    );
  }

  /// How many works in this library were added by a batch.
  Future<int> countBatchWorks(int batchId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM works w WHERE w.import_batch_id = ? '
      'AND w.sample_removed = 0 '
      'AND NOT EXISTS (SELECT 1 FROM trash t WHERE t.work_id = w.id)',
      <Object?>[batchId],
    );
    return ((rows.first['n'] as num?) ?? 0).toInt();
  }

  /// Every import batch, newest first, with how many fics it added are still
  /// active in the library.
  Future<List<ImportBatch>> listBatches({int limit = 100}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'import_batches',
      orderBy: 'started_at DESC, id DESC',
      limit: limit,
    );
    final List<ImportBatch> batches = <ImportBatch>[];
    for (final Map<String, Object?> row in rows) {
      final int id = (row['id']! as num).toInt();
      final int started = (row['started_at'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch;
      final int? finished = (row['finished_at'] as num?)?.toInt();
      batches.add(ImportBatch(
        id: id,
        startedAt:
            DateTime.fromMillisecondsSinceEpoch(started, isUtc: true).toLocal(),
        finishedAt: finished == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(finished, isUtc: true)
                .toLocal(),
        source: row['source'] as String?,
        label: row['label'] as String?,
        total: ((row['total'] as num?) ?? 0).toInt(),
        addedCount: await countBatchWorks(id),
      ));
    }
    return batches;
  }

  Future<ImportBatch?> findBatch(int batchId) async {
    final List<ImportBatch> all = await listBatches(limit: 100000);
    for (final ImportBatch batch in all) {
      if (batch.id == batchId) {
        return batch;
      }
    }
    return null;
  }

  // ---------------------------------------------------------- sample preview

  /// Fics marked as sample or test data only. Null-source, hand-added, AO3
  /// import, saved page and demo fics are never included.
  Future<List<RemovalPreviewItem>> previewSamples() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT w.id FROM works w '
      'WHERE w.import_source IN (?, ?) '
      'AND w.sample_removed = 0 '
      'AND NOT EXISTS (SELECT 1 FROM trash t WHERE t.work_id = w.id) '
      'ORDER BY w.title COLLATE NOCASE, w.id',
      <Object?>[WorkSources.sample, WorkSources.test],
    );
    final List<RemovalPreviewItem> items = <RemovalPreviewItem>[];
    for (final Map<String, Object?> row in rows) {
      final int id = (row['id']! as num).toInt();
      final Work? work = await _workDao.findById(id);
      if (work == null) {
        continue;
      }
      final String reason = work.importSource == WorkSources.sample
          ? 'Marked as sample data'
          : 'Marked as test data';
      items.add(RemovalPreviewItem(work: work, reason: reason));
    }
    return items;
  }

  // ----------------------------------------------------------- batch preview

  /// Fics that the chosen import batch added, with a flag when I changed one
  /// since the import. Fics that existed before the batch are not in the list.
  Future<List<RemovalPreviewItem>> previewBatch(int batchId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT w.id FROM works w WHERE w.import_batch_id = ? '
      'AND w.sample_removed = 0 '
      'AND NOT EXISTS (SELECT 1 FROM trash t WHERE t.work_id = w.id) '
      'ORDER BY w.id',
      <Object?>[batchId],
    );
    final List<RemovalPreviewItem> items = <RemovalPreviewItem>[];
    for (final Map<String, Object?> row in rows) {
      final Work? work = await _workDao.findById((row['id']! as num).toInt());
      if (work == null) {
        continue;
      }
      final List<String> changes = await _userChanges(work);
      items.add(RemovalPreviewItem(
        work: work,
        reason: 'Added by this import batch',
        userChanged: changes.isNotEmpty,
        changeReasons: changes,
      ));
    }
    return items;
  }

  /// Why a fic counts as changed by me after an import. The list is cautious:
  /// a wrong flag only keeps a fic unless I tick it.
  Future<List<String>> _userChanges(Work work) async {
    final List<String> reasons = <String>[];
    if ((work.notes ?? '').trim().isNotEmpty) {
      reasons.add('You added notes');
    }
    if (work.personalRating != null) {
      reasons.add('You rated it');
    }
    if (work.readingStatus != ReadingStatus.unread &&
        work.readingStatus != ReadingStatus.toBeRead) {
      reasons.add('You changed the reading status');
    }
    if (work.currentChapter != null && work.currentChapter! > 1) {
      reasons.add('You read part of it');
    }
    if (work.dateStarted != null || work.dateFinished != null) {
      reasons.add('You added reading dates');
    }
    if (work.timesRead > 0) {
      reasons.add('You marked it as read');
    }
    if (work.isFavorite) {
      reasons.add('You made it a favourite');
    }
    if (work.priority != Priority.none) {
      reasons.add('You set a priority');
    }
    if ((work.dropReason ?? '').trim().isNotEmpty) {
      reasons.add('You added a reason to stop');
    }
    if (work.localOverrides.isNotEmpty) {
      reasons.add('You corrected details by hand');
    }
    if (work.userEditedAt != null) {
      reasons.add('You edited it after the import');
    }
    if (work.isDownloaded) {
      reasons.add('You downloaded it');
    }
    if (work.tags.any((tag) =>
        tag.kind == TagKind.customLabel ||
        tag.kind == TagKind.mood ||
        tag.kind == TagKind.trope)) {
      reasons.add('You added your own labels or tags');
    }
    if (work.id != null) {
      final List<Map<String, Object?>> shelf = await _db.query(
        'shelf_works',
        columns: <String>['shelf_id'],
        where: 'work_id = ?',
        whereArgs: <Object?>[work.id],
        limit: 1,
      );
      if (shelf.isNotEmpty) {
        reasons.add('You put it on a shelf');
      }
      final List<Map<String, Object?>> trashed = await _db.query(
        'trash',
        columns: <String>['work_id'],
        where: 'work_id = ?',
        whereArgs: <Object?>[work.id],
        limit: 1,
      );
      if (trashed.isNotEmpty) {
        reasons.add('You moved it to the trash');
      }
    }
    return reasons;
  }

  // ---------------------------------------------------------------- removal

  /// Moves chosen sample or test fics to the trash. Every id must be marked as
  /// sample or test data; if any id is not, nothing is removed.
  Future<RemovalResult> removeWorks(
    List<int> ids, {
    required bool confirmed,
    String? activityAction,
  }) async {
    if (!confirmed) {
      throw StateError('Removal needs confirmation.');
    }
    final List<int> unique = ids.toSet().toList();
    if (unique.isEmpty) {
      return const RemovalResult(removedIds: <int>[]);
    }
    final Set<int> eligible = <int>{
      for (final RemovalPreviewItem item in await previewSamples())
        if (item.work.id != null) item.work.id!,
    };
    final List<int> bad = <int>[
      for (final int id in unique)
        if (!eligible.contains(id)) id,
    ];
    if (bad.isNotEmpty) {
      throw ArgumentError(
        'Only sample or test fics can be removed here. Nothing was removed.',
      );
    }
    final String action = activityAction ?? 'removed sample bookmarks';
    final String? note = await _backupAndNote(
      'Before removing sample bookmarks',
    );
    await _moveToTrash(unique, note: 'sample removal');
    await _log(
      action: action,
      summary:
          '${unique.length} ${unique.length == 1 ? 'fic' : 'fics'} moved to the trash. Undo can put them back.',
    );
    return RemovalResult(removedIds: unique, backupNote: note);
  }

  /// Moves old sample-looking fics that I chose from "Find possible sample
  /// fics" to the trash. Only ids returned by [findPossibleSampleFics] are
  /// accepted. Nothing is removed without an explicit confirmed list.
  Future<RemovalResult> removeSuggested(
    List<int> ids, {
    required bool confirmed,
  }) async {
    if (!confirmed) {
      throw StateError('Removal needs confirmation.');
    }
    final List<int> unique = ids.toSet().toList();
    if (unique.isEmpty) {
      return const RemovalResult(removedIds: <int>[]);
    }
    final Set<int> eligible = <int>{
      for (final SampleSuggestion suggestion in await findPossibleSampleFics())
        if (suggestion.work.id != null) suggestion.work.id!,
    };
    if (unique.any((int id) => !eligible.contains(id))) {
      throw ArgumentError(
        'Only fics chosen from the sample suggestions can be removed here. '
        'Nothing was removed.',
      );
    }
    final String? note = await _backupAndNote(
      'Before removing possible sample bookmarks',
    );
    await _moveToTrash(unique, note: 'sample suggestion removal');
    await _log(
      action: 'removed chosen possible sample bookmarks',
      summary:
          '${unique.length} ${unique.length == 1 ? 'fic' : 'fics'} moved to the trash. Undo can put them back.',
    );
    return RemovalResult(removedIds: unique, backupNote: note);
  }

  /// Moves chosen fics that the batch added to the trash. Fics that were
  /// already in the library before the batch do not carry its id and are never
  /// included. I choose which changed fics, if any, to tick.
  Future<RemovalResult> removeBatchWorks(
    List<int> ids,
    int batchId, {
    required bool confirmed,
    String? activityAction,
  }) async {
    if (!confirmed) {
      throw StateError('Removal needs confirmation.');
    }
    if (await findBatch(batchId) == null) {
      throw ArgumentError('That import batch was not found.');
    }
    final List<int> unique = ids.toSet().toList();
    if (unique.isEmpty) {
      return const RemovalResult(removedIds: <int>[]);
    }
    final List<RemovalPreviewItem> inBatch = await previewBatch(batchId);
    final Set<int> eligible = <int>{
      for (final RemovalPreviewItem item in inBatch)
        if (item.work.id != null) item.work.id!,
    };
    if (unique.any((int id) => !eligible.contains(id))) {
      throw ArgumentError(
        'Some fics were not added by this import batch. Nothing was removed.',
      );
    }
    final String? note = await _backupAndNote('Before undoing an import');
    await _moveToTrash(unique, note: 'undo import batch $batchId');
    await _log(
      action: activityAction ?? 'removed fics from an import batch',
      summary:
          '${unique.length} ${unique.length == 1 ? 'fic' : 'fics'} moved to the trash. Undo can put them back.',
    );
    return RemovalResult(removedIds: unique, backupNote: note);
  }

  /// Undo: puts chosen trashed fics back into the library.
  Future<int> restoreTrash(List<int> ids) async {
    final List<int> unique = ids.toSet().toList();
    if (unique.isEmpty) {
      return 0;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    int restored = 0;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in unique) {
        final int changed = await txn.delete(
          'trash',
          where: 'work_id = ?',
          whereArgs: <Object?>[id],
        );
        await txn.update(
          'works',
          <String, Object?>{'sample_removed': 0, 'updated_at': now},
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
        if (changed > 0) {
          restored++;
        }
      }
    });
    if (restored > 0) {
      await _log(
        action: 'put removed fics back',
        summary:
            '$restored ${restored == 1 ? 'fic was' : 'fics were'} put back from the trash.',
      );
    }
    return restored;
  }

  /// Finds fics that may have been sample or test data imported before the
  /// source marker existed. A title alone never makes a suggestion: there must
  /// be at least one other made-up signal. Nothing is selected or removed.
  Future<List<SampleSuggestion>> findPossibleSampleFics() async {
    final List<Work> works = await _workDao.all();
    final Set<int> active = <int>{
      for (final Map<String, Object?> row in await _db.rawQuery(
        'SELECT w.id FROM works w WHERE w.sample_removed = 0 '
        'AND NOT EXISTS (SELECT 1 FROM trash t WHERE t.work_id = w.id)',
      ))
        (row['id']! as num).toInt(),
    };
    final List<SampleSuggestion> suggestions = <SampleSuggestion>[];
    for (final Work work in works) {
      if (work.id != null && !active.contains(work.id)) {
        continue;
      }
      if (work.importSource != null && !work.isSampleOrTest) {
        continue;
      }
      final List<String> reasons = <String>[];
      if (work.importSource == WorkSources.sample ||
          work.importSource == WorkSources.test) {
        reasons.add(work.importSource == WorkSources.sample
            ? 'Marked as sample data'
            : 'Marked as test data');
      }
      final String? ao3Id = work.ao3Id?.trim();
      if (ao3Id != null && _sampleId.hasMatch(ao3Id)) {
        reasons.add('Has a sample or test ID');
      }
      bool fakeAuthor = false;
      for (final author in work.authors) {
        final String name = author.name.trim();
        if (SampleData.sampleAuthorHandles.contains(name.toLowerCase()) ||
            _fakeAuthorWord.hasMatch(name)) {
          fakeAuthor = true;
          break;
        }
      }
      if (fakeAuthor) {
        reasons.add('Uses a made-up sample author name');
      }
      bool fakeFandom = false;
      for (final tag in work.tags) {
        if (tag.kind == TagKind.fandom &&
            SampleData.sampleFandoms.contains(tag.name.trim())) {
          fakeFandom = true;
          break;
        }
      }
      if (fakeFandom) {
        reasons.add('Uses a made-up sample fandom');
      }
      final bool sampleTitle = SampleData.looksLikeSampleTitle(work.title);
      if (sampleTitle && (fakeAuthor || fakeFandom)) {
        reasons.add('Title matches the made-up sample title pattern');
      }
      // A title alone is never enough.
      if (reasons.isEmpty) {
        continue;
      }
      suggestions.add(SampleSuggestion(work: work, reasons: reasons));
    }
    suggestions.sort((SampleSuggestion a, SampleSuggestion b) =>
        a.work.title.toLowerCase().compareTo(b.work.title.toLowerCase()));
    return suggestions;
  }

  // ---------------------------------------------------------------- helpers

  Future<String?> _backupAndNote(String note) async {
    final bool ok = await _backup(note);
    if (!ok) {
      throw StateError(
        'The backup before removal did not pass its check. Nothing was removed.',
      );
    }
    return note;
  }

  Future<void> _moveToTrash(List<int> ids, {required String note}) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction<void>((Transaction txn) async {
      for (final int id in ids) {
        await txn.insert(
          'trash',
          <String, Object?>{
            'work_id': id,
            'trashed_at': now,
            'note': note,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await txn.update(
          'works',
          <String, Object?>{'sample_removed': 1, 'updated_at': now},
          where: 'id = ?',
          whereArgs: <Object?>[id],
        );
      }
    });
  }

  Future<void> _log({
    required String action,
    required String summary,
  }) async {
    final ActivityLog? log = _activityLog;
    if (log == null) {
      return;
    }
    try {
      await log.add(
        kind: ActivityKind.other,
        action: action,
        summary: summary,
      );
    } on Object {
      // A log that cannot be written never undoes a removal.
    }
  }
}
