/// Making, reading and merging the `.ficsync` file.
///
/// Rules from MASTER_PROMPT.md:
/// - merge, never replace; match by AO3 id and by the permanent id;
/// - importing twice changes nothing;
/// - back up before an import, and offer to undo the last one;
/// - refuse a damaged or newer-version file without half-importing;
/// - never put the AO3 password, the session, the PIN or a device folder path
///   in the file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../safety/activity_log.dart';
import 'package:sqflite/sqflite.dart' hide Database;

import '../backup/backup_service.dart';
import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'sync_file.dart';
import 'sync_merge.dart';

/// Keys the sync file keeps in `sync_state`.
class SyncKeys {
  const SyncKeys._();

  static const String folder = 'sync.folder';
  static const String autoExport = 'sync.autoExport';
  static const String includeFiles = 'sync.includeFiles';
  static const String deviceId = 'sync.deviceId';
  static const String lastExportAt = 'sync.lastExportAt';
  static const String lastImportAt = 'sync.lastImportAt';
  static const String undoBackup = 'sync.lastImportBackup';
}

/// One work that the file would add or change on this device.
class WorkChange {
  const WorkChange(this.work, this.isNew, this.conflicts, {this.before});

  final Work work;
  final bool isNew;
  final List<FieldConflict> conflicts;

  /// The work on this device before the merge, when it already existed.
  final Work? before;

  String get label => work.title;
}

/// What an import would do, before it does anything.
class SyncPlan {
  SyncPlan({
    required this.file,
    required this.works,
    required this.settings,
    required this.positions,
    required this.missingWorks,
    required this.files,
    this.deviceName = 'Another device',
    this.createdAt,
  });

  final File file;
  final List<WorkChange> works;
  final List<FieldConflict> conflicts = <FieldConflict>[];

  /// Shared settings the file carries.
  final Map<String, String> settings;

  /// Reading places, newest first for each work.
  final List<SyncPosition> positions;

  /// Works in the file that this device does not have yet: nothing is lost by
  /// adding them, so they are counted apart.
  final List<WorkChange> missingWorks;

  /// Story files inside the zip, if any.
  final Map<String, List<int>> files;

  final String deviceName;
  final DateTime? createdAt;

  int get newCount => missingWorks.length;
  int get changedCount => works.length;

  int get conflictCount =>
      works.fold<int>(
          0, (int sum, WorkChange item) => sum + item.conflicts.length) +
      missingWorks.fold<int>(
          0, (int sum, WorkChange item) => sum + item.conflicts.length);

  bool get isNothing =>
      works.isEmpty && missingWorks.isEmpty && settings.isEmpty;
}

/// What an export did.
class SyncExportResult {
  const SyncExportResult({
    required this.file,
    required this.workCount,
    required this.sizeBytes,
    required this.includedFiles,
  });

  final File file;
  final int workCount;
  final int sizeBytes;
  final int includedFiles;
}

class SyncFileService {
  SyncFileService({
    required AppDatabase database,
    required WorkDao workDao,
    required BackupService backups,
    required String rootFolder,
    required String appVersion,
    String? deviceName,
    DateTime Function()? now,
  })  : _database = database,
        _workDao = workDao,
        _backups = backups,
        _rootFolder = rootFolder,
        _appVersion = appVersion,
        _deviceName = deviceName,
        _now = now ?? DateTime.now;

  static const int keepVersions = 5;

  final AppDatabase _database;
  final WorkDao _workDao;
  final BackupService _backups;
  final String _rootFolder;
  final String _appVersion;
  final String? _deviceName;
  final DateTime Function() _now;

  String get deviceName {
    final String? given = _deviceName;
    if (given != null && given.trim().isNotEmpty) {
      return given.trim();
    }
    if (Platform.isAndroid) {
      return 'Android';
    }
    final String host = Platform.localHostname.trim();
    return host.isEmpty ? 'Windows' : host;
  }

  // --------------------------------------------------------------- settings

  Future<String?> readState(String key) async {
    final List<Map<String, Object?>> rows = await _database.db.query(
      'sync_state',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> writeState(String key, String? value) async {
    if (value == null) {
      await _database.db
          .delete('sync_state', where: 'key = ?', whereArgs: <Object?>[key]);
      return;
    }
    await _database.db.insert(
      'sync_state',
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// The permanent id for this device. Made once and kept.
  Future<String> deviceId() async {
    final String? saved = await readState(SyncKeys.deviceId);
    if (saved != null && saved.trim().isNotEmpty) {
      return saved;
    }
    final String made = newSyncId();
    await writeState(SyncKeys.deviceId, made);
    return made;
  }

  /// Where exports go. A folder I choose, or `sync` inside the app folder.
  Future<Directory> folder() async {
    final String? saved = await readState(SyncKeys.folder);
    if (saved != null && saved.trim().isNotEmpty) {
      return Directory(saved);
    }
    return Directory(p.join(_rootFolder, 'sync'));
  }

  Future<void> setFolder(String? path) async {
    await writeState(SyncKeys.folder, path);
  }

  Future<bool> autoExport() async =>
      (await readState(SyncKeys.autoExport)) == 'true';

  Future<void> setAutoExport(bool value) async =>
      writeState(SyncKeys.autoExport, value ? 'true' : 'false');

  Future<bool> includeFiles() async =>
      (await readState(SyncKeys.includeFiles)) == 'true';

  Future<void> setIncludeFiles(bool value) async =>
      writeState(SyncKeys.includeFiles, value ? 'true' : 'false');

  DateTime? _time(String? value) =>
      value == null ? null : DateTime.tryParse(value);

  // ----------------------------------------------------------------- export

  /// Writes the file. After it is written, older exports are trimmed to five.
  Future<SyncExportResult> export({
    Directory? into,
    bool? withFiles,
    String? password,
  }) async {
    final Directory target = into ?? await folder();
    await target.create(recursive: true);
    await _ensureSyncIds();
    final DateTime at = _now();
    final List<Work> works = await _workDao.all();
    final Map<int, String> syncIds = <int, String>{
      for (final Work work in works)
        if (work.id != null && work.syncId != null) work.id!: work.syncId!,
    };

    final bool files = withFiles ?? await includeFiles();
    final List<SyncDownload> downloads = <SyncDownload>[];
    final Map<String, File> toZip = <String, File>{};
    if (files) {
      for (final Map<String, Object?> row in await _database.db.query(
        'downloads',
        where: 'is_current = 1',
      )) {
        final int? workId = row['work_id'] as int?;
        final String? workSyncId = workId == null ? null : syncIds[workId];
        final String? path = row['file_path'] as String?;
        if (workSyncId == null || path == null) {
          continue;
        }
        final File source = File(path);
        if (!source.existsSync()) {
          continue;
        }
        final String name =
            'files/$workSyncId-${p.basename(path).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
        toZip[name] = source;
        downloads.add(SyncDownload(
          workSyncId: workSyncId,
          format: DownloadFormat.fromDb(row['format']) ?? DownloadFormat.epub,
          sizeBytes: row['size_bytes'] is int ? row['size_bytes']! as int : 0,
          downloadedAt: DateTime.fromMillisecondsSinceEpoch(
            row['downloaded_at'] is int ? row['downloaded_at']! as int : 0,
            isUtc: true,
          ).toLocal(),
          fileName: name,
        ));
      }
    }

    final SyncFile file = SyncFile(
      createdAt: at,
      deviceId: await deviceId(),
      deviceName: deviceName,
      appVersion: _appVersion,
      works: <SyncWork>[
        for (final Work work in works)
          if (work.syncId != null)
            SyncWork(
              syncId: work.syncId!,
              map: work.toMap(),
              tags: work.tags,
              authors: work.authors,
            ),
      ],
      settings: await _sharedSettings(),
      downloads: downloads,
      positions: await _positions(syncIds),
    );

    final File out = File(p.join(target.path, syncFileName(deviceName, at)));
    final File written = await const SyncArchiveCodec()
        .write(file, out, files: toZip, password: password);
    await writeState(SyncKeys.lastExportAt, at.toIso8601String());
    await _keepFive(target);
    await _logActivity(
      kind: ActivityKind.sync,
      action: 'exported a sync file',
      summary:
          '${p.basename(written.path)} · ${works.length} fics${password != null && password.isNotEmpty ? ' · locked' : ''}',
    );
    return SyncExportResult(
      file: written,
      workCount: works.length,
      sizeBytes: written.lengthSync(),
      includedFiles: toZip.length,
    );
  }

  /// Writes the file only when I turned "write on close" on.
  Future<SyncExportResult?> exportIfEnabled() async {
    if (!await autoExport()) {
      return null;
    }
    return export();
  }

  Future<Map<String, String>> _sharedSettings() async {
    final Map<String, String> values = <String, String>{};
    final List<Map<String, Object?>> rows =
        await _database.db.query('settings');
    for (final Map<String, Object?> row in rows) {
      final String? key = row['key'] as String?;
      final Object? value = row['value'];
      if (key == null || value is! String) {
        continue;
      }
      if (SyncFile.isSharedSetting(key)) {
        values[key] = value;
      }
    }
    return values;
  }

  Future<List<SyncPosition>> _positions(Map<int, String> syncIds) async {
    final List<Map<String, Object?>> rows =
        await _database.db.query('reading_positions');
    final List<SyncPosition> positions = <SyncPosition>[];
    for (final Map<String, Object?> row in rows) {
      final int? workId = row['work_id'] as int?;
      final String? syncId = workId == null ? null : syncIds[workId];
      if (syncId == null) {
        continue;
      }
      positions.add(SyncPosition(
        workSyncId: syncId,
        chapterIndex:
            row['chapter_index'] is int ? row['chapter_index']! as int : 0,
        paragraphIndex:
            row['paragraph_index'] is int ? row['paragraph_index']! as int : 0,
        scrollOffset: row['scroll_offset'] is num
            ? (row['scroll_offset']! as num).toDouble()
            : 0,
        percent:
            row['percent'] is num ? (row['percent']! as num).toDouble() : 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at'] is int ? row['updated_at']! as int : 0,
          isUtc: true,
        ).toLocal(),
      ));
    }
    return positions;
  }

  /// Keeps the newest five exports in the folder. Files made by hand are left
  /// alone: only `fic-tracker-….ficsync` names are ours.
  Future<void> _keepFive(Directory folder) async {
    if (!folder.existsSync()) {
      return;
    }
    final List<File> ours = folder
        .listSync()
        .whereType<File>()
        .where((File file) => isSyncFileName(file.path))
        .toList()
      ..sort((File a, File b) =>
          b.statSync().modified.compareTo(a.statSync().modified));
    for (final File file in ours.skip(keepVersions)) {
      try {
        file.deleteSync();
      } on Object {
        // A file I cannot delete is kept; it is not lost.
      }
    }
  }

  /// Gives every work its permanent id once. A work keeps that id for good.
  Future<void> _ensureSyncIds() async {
    final List<Map<String, Object?>> rows = await _database.db.query(
      'works',
      columns: <String>['id'],
      where: 'sync_id IS NULL',
    );
    if (rows.isEmpty) {
      return;
    }
    await _database.db.transaction<void>((Transaction txn) async {
      for (final Map<String, Object?> row in rows) {
        await txn.update(
          'works',
          <String, Object?>{'sync_id': newSyncId()},
          where: 'id = ?',
          whereArgs: <Object?>[row['id']],
        );
      }
    });
  }

  // ----------------------------------------------------------------- import

  /// Reads a file and works out what it would change. Nothing is written.
  /// A locked file needs [password]; without it, the call throws and no part
  /// of the library changes.
  Future<SyncPlan> preview(File file, {String? password}) async {
    return previewOf(
      await const SyncArchiveCodec().read(file, password: password),
      file: file,
    );
  }

  Future<SyncPlan> previewOf(SyncArchiveData data, {File? file}) async {
    await _ensureSyncIds();
    final SyncFile incoming = data.sync;
    final List<Work> localWorks = await _workDao.all();
    final Map<String, Work> bySyncId = <String, Work>{
      for (final Work work in localWorks)
        if (work.syncId != null) work.syncId!: work,
    };
    final Map<String, Work> byAo3Id = <String, Work>{
      for (final Work work in localWorks)
        if (work.ao3Id != null) work.ao3Id!: work,
    };
    final Map<String, SyncWork> bases = await _bases();
    const SyncMerger merger = SyncMerger();

    final List<WorkChange> changed = <WorkChange>[];
    final List<WorkChange> added = <WorkChange>[];
    for (final SyncWork theirs in incoming.works) {
      Work? mine = bySyncId[theirs.syncId];
      final Object? ao3Id = theirs.map['ao3_id'];
      if (mine == null && ao3Id is String && ao3Id.isNotEmpty) {
        mine = byAo3Id[ao3Id];
        if (mine != null) {
          // The same work, met for the first time with its permanent id.
          await _database.db.update(
            'works',
            <String, Object?>{'sync_id': theirs.syncId},
            where: 'id = ?',
            whereArgs: <Object?>[mine.id],
          );
          bySyncId[theirs.syncId] = mine;
          bases[theirs.syncId] = bases[theirs.syncId] ?? theirs;
        }
      }
      final WorkMerge merge = merger.merge(
        theirs: theirs,
        mine: mine,
        base: bases[theirs.syncId],
      );
      final Work merged = merge.build();
      if (merge.isNew) {
        added.add(WorkChange(merged, true, merge.conflicts));
        continue;
      }
      if (_wouldChange(mine!, merged)) {
        changed.add(
          WorkChange(merged, false, merge.conflicts, before: mine),
        );
      }
    }

    final SyncPlan plan = SyncPlan(
      file: file ?? File(''),
      works: changed,
      missingWorks: added,
      settings: incoming.settings,
      positions: incoming.positions,
      files: data.files,
      deviceName: incoming.deviceName,
      createdAt: incoming.createdAt,
    );
    for (final WorkChange item in <WorkChange>[...changed, ...added]) {
      plan.conflicts.addAll(item.conflicts);
    }
    return plan;
  }

  bool _wouldChange(Work before, Work after) {
    if (before.updatedAt?.millisecondsSinceEpoch !=
        after.updatedAt?.millisecondsSinceEpoch) {
      return true;
    }
    return jsonEncode(before.toMap()) != jsonEncode(after.toMap());
  }

  Future<Map<String, SyncWork>> _bases() async {
    final List<Map<String, Object?>> rows = await _database.db
        .query('sync_base', columns: <String>['sync_id', 'data']);
    final Map<String, SyncWork> bases = <String, SyncWork>{};
    for (final Map<String, Object?> row in rows) {
      final String? id = row['sync_id'] as String?;
      final String? text = row['data'] as String?;
      if (id == null || text == null) {
        continue;
      }
      try {
        final Object? decoded = jsonDecode(text);
        if (decoded is Map<String, Object?>) {
          final SyncWork? work = SyncWork.fromJson(decoded);
          if (work != null) {
            bases[id] = work;
          }
        }
      } on Object {
        // A base that cannot be read only makes the merge more careful.
      }
    }
    return bases;
  }

  /// Writes the plan. A backup comes first, and is kept for Undo.
  Future<int> apply(
    SyncPlan plan, {
    bool keepMine = false,
    bool makeBackup = true,
    bool copyFiles = true,
  }) async {
    if (plan.isNothing && plan.files.isEmpty) {
      return 0;
    }
    if (makeBackup) {
      final BackupInfo info =
          await _backups.createBackup(note: 'Before a sync file import');
      if (!info.isVerified) {
        throw const SyncFileException(
          'The backup before the import did not pass its check, so nothing was '
          'imported.',
        );
      }
      await writeState(SyncKeys.undoBackup, info.path);
    }

    const SyncMerger merger = SyncMerger();
    final DateTime at = _now();
    int written = 0;
    await _database.db.transaction<void>((Transaction txn) async {
      for (final WorkChange item in <WorkChange>[
        ...plan.missingWorks,
        ...plan.works,
      ]) {
        final Work work = keepMine && item.conflicts.isNotEmpty
            ? _withMyWords(item)
            : item.work;
        final Map<String, Object?> map = work.toMap();
        int id;
        if (item.isNew) {
          final Map<String, Object?> row = map..remove('id');
          row['sync_id'] = work.syncId;
          id = await txn.insert('works', row);
        } else {
          id = work.id!;
          final Map<String, Object?> row = map
            ..remove('id')
            ..['updated_at'] = at.millisecondsSinceEpoch;
          await txn
              .update('works', row, where: 'id = ?', whereArgs: <Object?>[id]);
          await txn.delete('work_tags',
              where: 'work_id = ?', whereArgs: <Object?>[id]);
          await txn.delete('work_authors',
              where: 'work_id = ?', whereArgs: <Object?>[id]);
        }
        await _saveRelations(txn, id, work);
        final Work saved = work.copyWith(id: id, updatedAt: at);
        final SyncBase base = merger.baseFor(
          WorkMerge(
            syncId: work.syncId ?? newSyncId(),
            isNew: item.isNew,
            map: saved.toMap(),
            tags: saved.tags,
            authors: saved.authors,
            local: saved,
            conflicts: const <FieldConflict>[],
          ),
          saved,
        );
        await txn.insert(
          'sync_base',
          <String, Object?>{
            'sync_id': base.syncId,
            'data': base.json,
            'updated_at': base.at.millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        written++;
      }

      for (final MapEntry<String, String> setting in plan.settings.entries) {
        if (!SyncFile.isSharedSetting(setting.key)) {
          continue;
        }
        await txn.insert(
          'settings',
          <String, Object?>{'key': setting.key, 'value': setting.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final SyncPosition position in plan.positions) {
        final List<Map<String, Object?>> rows = await txn.query(
          'works',
          columns: <String>['id'],
          where: 'sync_id = ?',
          whereArgs: <Object?>[position.workSyncId],
          limit: 1,
        );
        if (rows.isEmpty) {
          continue;
        }
        final int workId = rows.first['id']! as int;
        final List<Map<String, Object?>> existing = await txn.query(
          'reading_positions',
          columns: <String>['updated_at'],
          where: 'work_id = ?',
          whereArgs: <Object?>[workId],
          limit: 1,
        );
        final int oldAt =
            existing.isEmpty || existing.first['updated_at'] is! int
                ? 0
                : existing.first['updated_at']! as int;
        if (position.updatedAt.millisecondsSinceEpoch <= oldAt) {
          continue;
        }
        await txn.insert(
          'reading_positions',
          <String, Object?>{
            'work_id': workId,
            'chapter_index': position.chapterIndex,
            'paragraph_index': position.paragraphIndex,
            'scroll_offset': position.scrollOffset,
            'percent': position.percent,
            'scrollable': 1,
            'updated_at': position.updatedAt.millisecondsSinceEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    await writeState(SyncKeys.lastImportAt, at.toIso8601String());
    if (copyFiles && plan.files.isNotEmpty) {
      final Directory into = Directory(_rootFolder);
      for (final MapEntry<String, List<int>> entry in plan.files.entries) {
        final String name = p.basename(entry.key);
        final File out = File(p.join(into.path, 'sync-files', name));
        await out.parent.create(recursive: true);
        if (out.existsSync()) {
          continue;
        }
        await out.writeAsBytes(entry.value, flush: true);
      }
    }
    await _logActivity(
      kind: ActivityKind.import,
      action: 'imported a sync file',
      summary: '$written fics were added or brought up to date',
    );
    return written;
  }

  /// One line in the device-only log. A log that cannot be written never
  /// stops a sync file.
  Future<void> _logActivity({
    required ActivityKind kind,
    required String action,
    required String summary,
  }) async {
    try {
      await ActivityLog(rootFolder: _rootFolder).add(
        kind: kind,
        action: action,
        summary: summary,
      );
    } on Object {
      // The file is the important part.
    }
  }

  /// Rebuilds one work with my words in the fields that both sides changed.
  Work _withMyWords(WorkChange item) {
    final Work work = item.work;
    final Map<String, Object?> mine = <String, Object?>{...work.toMap()};
    for (final FieldConflict conflict in item.conflicts) {
      if (conflict.field == 'bookmark_tags') {
        continue;
      }
      mine[conflict.field] = conflict.mine;
    }
    List<Tag> tags = work.tags;
    final Work? before = item.before;
    if (before != null &&
        item.conflicts.any((FieldConflict c) => c.field == 'bookmark_tags')) {
      final List<Tag> all = <Tag>[
        ...work.tags.where((Tag tag) => tag.kind != TagKind.bookmark),
        ...before.bookmarkTags,
      ];
      tags = <Tag>[
        for (int i = 0; i < all.length; i++) all[i].copyWith(position: i),
      ];
    }
    return Work.fromMap(mine, tags: tags, authors: work.authors).copyWith(
      id: work.id,
      syncId: work.syncId,
      filePath: work.filePath,
    );
  }

  /// Tags and authors are saved in their own tables, like the rest of the app.
  Future<void> _saveRelations(Transaction txn, int workId, Work work) async {
    int position = 0;
    final List<Map<String, Object?>> existingTags =
        await txn.query('tags', columns: <String>['id', 'name', 'kind']);
    final Map<String, int> tagIds = <String, int>{
      for (final Map<String, Object?> row in existingTags)
        '${row['kind']}\u0000${row['name']}': row['id']! as int,
    };
    for (final Tag tag in work.tags) {
      final String key = '${tag.kind.dbValue}\u0000${tag.name}';
      int? id = tagIds[key];
      if (id == null) {
        id = await txn.insert(
          'tags',
          <String, Object?>{'name': tag.name, 'kind': tag.kind.dbValue},
        );
        tagIds[key] = id;
      }
      await txn.insert(
        'work_tags',
        <String, Object?>{
          'work_id': workId,
          'tag_id': id,
          'position': position,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      position++;
    }

    final List<Map<String, Object?>> existingAuthors =
        await txn.query('authors', columns: <String>['id', 'name']);
    final Map<String, int> authorIds = <String, int>{
      for (final Map<String, Object?> row in existingAuthors)
        '${row['name']}': row['id']! as int,
    };
    int authorPosition = 0;
    for (final author in work.authors) {
      int? id = authorIds[author.name];
      if (id == null) {
        id = await txn.insert(
          'authors',
          <String, Object?>{'name': author.name, 'ao3_url': author.ao3Url},
        );
        authorIds[author.name] = id;
      }
      await txn.insert(
        'work_authors',
        <String, Object?>{
          'work_id': workId,
          'author_id': id,
          'position': authorPosition,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      authorPosition++;
    }
  }

  /// Puts the library back as it was before the last import.
  Future<void> undoLastImport() async {
    final String? path = await readState(SyncKeys.undoBackup);
    if (path == null || !File(path).existsSync()) {
      throw const SyncFileException(
        'There is no copy from before the last import to go back to.',
      );
    }
    await _backups.restore(path);
    await writeState(SyncKeys.undoBackup, null);
  }

  /// The newest file in the folder that is newer than the last import, when
  /// there is one. Used to offer an import from my other device.
  Future<File?> newerFile() async {
    final Directory target = await folder();
    if (!target.existsSync()) {
      return null;
    }
    final DateTime? lastImport = _time(await readState(SyncKeys.lastImportAt));
    final List<File> files = target
        .listSync()
        .whereType<File>()
        .where((File file) => isSyncFileName(file.path))
        .toList()
      ..sort((File a, File b) =>
          b.statSync().modified.compareTo(a.statSync().modified));
    if (files.isEmpty) {
      return null;
    }
    final File newest = files.first;
    if (lastImport == null) {
      return newest;
    }
    return newest.statSync().modified.isAfter(lastImport) ? newest : null;
  }

  /// Size of the story files a file holds, so I can see it before importing.
  Future<int> filesSize(SyncPlan plan) async {
    int total = 0;
    for (final List<int> bytes in plan.files.values) {
      total += bytes.length;
    }
    return total;
  }
}
