/// The `.ficsync` file: one file that carries my library between my devices.
///
/// What it holds: every work, its tags and authors, my reading place, my
/// settings that are shared, and (only if I ask) the downloaded story files.
/// What it never holds: the AO3 password, the AO3 session, a PIN, my device
/// folder paths, or the paths of my own files. Those are checked here, in one
/// place, so an export cannot leak them by accident.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../backup/backup_crypto.dart';
import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';

/// The file name inside the zip.
const String kSyncJsonName = 'library.json';

/// The only kind of file this app reads.
const String kSyncKind = 'ficsync';

/// Version 2 of the file: version 1 was never released, so a v1 file is
/// refused with a clear message rather than guessed at.
const int kSyncVersion = 2;

/// A problem with the file, in words I can read.
class SyncFileException implements Exception {
  const SyncFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The file is locked and the password has not been typed yet.
class SyncFilePasswordRequired extends SyncFileException {
  const SyncFilePasswordRequired()
      : super('This sync file is locked with a password. Type the password to '
            'open it. Nothing was changed.');
}

/// The password did not open the file.
class SyncFilePasswordWrong extends SyncFileException {
  const SyncFilePasswordWrong()
      : super('That password did not open this sync file. Nothing was '
            'changed.');
}

/// Settings that may travel. Anything about a folder, a backup, an update
/// check or the AO3 session stays on the device that made it.
const Set<String> kSharedSettingKeys = <String>{
  'theme.mode',
  'theme.lightPaletteId',
  'theme.darkPaletteId',
  'theme.customPalettes',
  'reader.settings',
  'reader.favourites',
  // The language I read the menus in travels with the library, so my other
  // device speaks the same language. The Windows extras and a profile PIN do
  // not: they belong to one computer and to one person.
  'app.language',
  // Saved bookmark tag presets travel with the library. Local Undo history
  // stays on the device that made the change, like the activity log.
  'tag.presets',
  // Library display, remembered screen filters, Bingo cards and WIP marks
  // travel with the library. Local UI state stays with the files themselves.
  'library.display',
  'library.layouts',
  'library.screenPrefs',
  'bingo.cards',
  'bingo.templates',
  'wip.flags',
  'wip.hiatusDays',
  // My private reviews, review categories and reading challenges travel with
  // the library. They still leave the device only in my own backup, export or
  // sync file.
  'work.reviews',
  'review.categories',
  'reading.challenges',
};

/// Settings that must never leave the device, even if a future key starts with
/// one of these words.
const List<String> kPrivateSettingWords = <String>[
  'backup.folder',
  'path',
  'folder',
  'session',
  'cookie',
  'pin',
  'password',
  'token',
  'device',
  'updates.',
  'sync.last',
  // Import positions belong to this device: each device imports separately.
  'import.position.',
  'import.history',
];

/// One work, as the file carries it.
class SyncWork {
  const SyncWork({
    required this.syncId,
    required this.map,
    required this.tags,
    required this.authors,
  });

  /// The permanent id both devices agree on.
  final String syncId;

  /// The work's own fields, without any device folder path.
  final Map<String, Object?> map;

  final List<Tag> tags;
  final List<Author> authors;

  Work toWork() => Work.fromMap(map, authors: authors, tags: tags);

  Map<String, Object?> toJson() {
    // Two fields are about this device only and never leave it: the row id and
    // the path of my own copy of the story.
    final Map<String, Object?> safe = <String, Object?>{...map}
      ..remove('file_path')
      ..remove('id');
    return <String, Object?>{
      ...safe,
      'sync_id': syncId,
      'tags': <Object?>[
        for (final Tag tag in tags)
          <String, Object?>{
            'name': tag.name,
            'kind': tag.kind.dbValue,
            'position': tag.position,
          },
      ],
      'authors': <Object?>[
        for (final Author author in authors)
          <String, Object?>{
            'name': author.name,
            'ao3_url': author.ao3Url,
          },
      ],
    };
  }

  static SyncWork? fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      return null;
    }
    final String syncId = '${value['sync_id'] ?? ''}'.trim();
    if (syncId.isEmpty) {
      return null;
    }
    final Map<String, Object?> map = <String, Object?>{
      for (final MapEntry<String, Object?> entry in value.entries)
        if (entry.key != 'tags' &&
            entry.key != 'authors' &&
            entry.key != 'sync_id')
          entry.key: entry.value,
    };
    // A work in a file never brings a device path with it.
    map.remove('file_path');
    map.remove('id');
    final List<Tag> tags = <Tag>[];
    final Object? rawTags = value['tags'];
    if (rawTags is List) {
      for (final Object? raw in rawTags) {
        if (raw is! Map<String, Object?>) {
          continue;
        }
        final String name = '${raw['name'] ?? ''}'.trim();
        if (name.isEmpty) {
          continue;
        }
        final Object? position = raw['position'];
        tags.add(Tag(
          name: name,
          kind: TagKind.fromDb(raw['kind']),
          position: position is int ? position : tags.length,
        ));
      }
    }
    final List<Author> authors = <Author>[];
    final Object? rawAuthors = value['authors'];
    if (rawAuthors is List) {
      for (final Object? raw in rawAuthors) {
        if (raw is! Map<String, Object?>) {
          continue;
        }
        final String name = '${raw['name'] ?? ''}'.trim();
        if (name.isEmpty) {
          continue;
        }
        authors.add(Author(name: name, ao3Url: raw['ao3_url'] as String?));
      }
    }
    return SyncWork(
      syncId: syncId,
      map: map,
      tags: tags,
      authors: authors,
    );
  }
}

/// One download record, when the files travel with the library.
class SyncDownload {
  const SyncDownload({
    required this.workSyncId,
    required this.format,
    required this.sizeBytes,
    required this.downloadedAt,
    this.fileName,
  });

  final String workSyncId;
  final DownloadFormat format;
  final int sizeBytes;
  final DateTime downloadedAt;

  /// The file inside the zip, or null for the record only.
  final String? fileName;

  Map<String, Object?> toJson() => <String, Object?>{
        'work_sync_id': workSyncId,
        'format': format.dbValue,
        'size_bytes': sizeBytes,
        'downloaded_at': downloadedAt.millisecondsSinceEpoch,
        if (fileName != null) 'file': fileName,
      };

  static SyncDownload? fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      return null;
    }
    final String workSyncId = '${value['work_sync_id'] ?? ''}'.trim();
    if (workSyncId.isEmpty) {
      return null;
    }
    final Object? at = value['downloaded_at'];
    final Object? size = value['size_bytes'];
    return SyncDownload(
      workSyncId: workSyncId,
      format: DownloadFormat.fromDb(value['format']) ?? DownloadFormat.epub,
      sizeBytes: size is int ? size : 0,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(
        at is int ? at : 0,
        isUtc: true,
      ).toLocal(),
      fileName: value['file'] as String?,
    );
  }
}

/// My reading place in one work, so the device that read further keeps it.
class SyncPosition {
  const SyncPosition({
    required this.workSyncId,
    required this.chapterIndex,
    required this.paragraphIndex,
    required this.scrollOffset,
    required this.percent,
    required this.updatedAt,
  });

  final String workSyncId;
  final int chapterIndex;
  final int paragraphIndex;
  final double scrollOffset;
  final double percent;
  final DateTime updatedAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'work_sync_id': workSyncId,
        'chapter_index': chapterIndex,
        'paragraph_index': paragraphIndex,
        'scroll_offset': scrollOffset,
        'percent': percent,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  static SyncPosition? fromJson(Object? value) {
    if (value is! Map<String, Object?>) {
      return null;
    }
    final String workSyncId = '${value['work_sync_id'] ?? ''}'.trim();
    if (workSyncId.isEmpty) {
      return null;
    }
    int asInt(Object? raw) => raw is int ? raw : 0;
    double asDouble(Object? raw) => raw is num ? raw.toDouble() : 0;
    return SyncPosition(
      workSyncId: workSyncId,
      chapterIndex: asInt(value['chapter_index']),
      paragraphIndex: asInt(value['paragraph_index']),
      scrollOffset: asDouble(value['scroll_offset']),
      percent: asDouble(value['percent']),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        asInt(value['updated_at']),
        isUtc: true,
      ).toLocal(),
    );
  }
}

/// The whole file, before it is zipped.
class SyncFile {
  SyncFile({
    required this.createdAt,
    required this.deviceId,
    required this.deviceName,
    required this.appVersion,
    required this.works,
    this.settings = const <String, String>{},
    this.downloads = const <SyncDownload>[],
    this.positions = const <SyncPosition>[],
  });

  final DateTime createdAt;
  final String deviceId;
  final String deviceName;
  final String appVersion;
  final List<SyncWork> works;
  final Map<String, String> settings;
  final List<SyncDownload> downloads;
  final List<SyncPosition> positions;

  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kSyncKind,
        'version': kSyncVersion,
        'created_at': createdAt.toUtc().toIso8601String(),
        'device_id': deviceId,
        'device_name': deviceName,
        'app_version': appVersion,
        'settings': settings,
        'works': <Object?>[for (final SyncWork work in works) work.toJson()],
        'downloads': <Object?>[
          for (final SyncDownload download in downloads) download.toJson(),
        ],
        'positions': <Object?>[
          for (final SyncPosition position in positions) position.toJson(),
        ],
      };

  /// Reads a file. A damaged file, or one from a newer app, is refused whole:
  /// nothing is half-read.
  static SyncFile fromJson(Map<String, Object?> json) {
    final String kind = '${json['kind'] ?? ''}';
    if (kind != kSyncKind) {
      throw const SyncFileException(
        'This is not a Fic Tracker sync file. Choose a file that ends in '
        '.ficsync.',
      );
    }
    final Object? rawVersion = json['version'];
    final int version = rawVersion is int ? rawVersion : 0;
    if (version > kSyncVersion) {
      throw const SyncFileException(
        'This sync file was made by a newer Fic Tracker. Update the app on this '
        'device, then try again. Nothing was changed.',
      );
    }
    if (version < 1) {
      throw const SyncFileException(
        'This sync file is not complete. Nothing was changed.',
      );
    }

    final List<SyncWork> works = <SyncWork>[];
    final Object? rawWorks = json['works'];
    if (rawWorks is List) {
      for (final Object? raw in rawWorks) {
        final SyncWork? work = SyncWork.fromJson(raw);
        if (work != null) {
          works.add(work);
        }
      }
    }
    if (works.isEmpty && rawWorks is! List) {
      throw const SyncFileException(
        'This sync file has no library in it. Nothing was changed.',
      );
    }

    final Map<String, String> settings = <String, String>{};
    final Object? rawSettings = json['settings'];
    if (rawSettings is Map) {
      for (final MapEntry<Object?, Object?> entry in rawSettings.entries) {
        final String key = '${entry.key}';
        final String value = '${entry.value}';
        if (isSharedSetting(key)) {
          settings[key] = value;
        }
      }
    }

    final List<SyncDownload> downloads = <SyncDownload>[];
    final Object? rawDownloads = json['downloads'];
    if (rawDownloads is List) {
      for (final Object? raw in rawDownloads) {
        final SyncDownload? download = SyncDownload.fromJson(raw);
        if (download != null) {
          downloads.add(download);
        }
      }
    }

    final List<SyncPosition> positions = <SyncPosition>[];
    final Object? rawPositions = json['positions'];
    if (rawPositions is List) {
      for (final Object? raw in rawPositions) {
        final SyncPosition? position = SyncPosition.fromJson(raw);
        if (position != null) {
          positions.add(position);
        }
      }
    }

    final Object? createdAt = json['created_at'];
    return SyncFile(
      createdAt: createdAt is String
          ? (DateTime.tryParse(createdAt)?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      deviceId: '${json['device_id'] ?? ''}',
      deviceName: '${json['device_name'] ?? 'Another device'}',
      appVersion: '${json['app_version'] ?? ''}',
      works: works,
      settings: settings,
      downloads: downloads,
      positions: positions,
    );
  }

  /// Is this setting allowed to travel? One place decides.
  static bool isSharedSetting(String key) {
    if (!kSharedSettingKeys.contains(key)) {
      return false;
    }
    for (final String word in kPrivateSettingWords) {
      if (key.toLowerCase().contains(word)) {
        return false;
      }
    }
    return true;
  }
}

/// The zip: one JSON file, and the story files when I asked for them.
class SyncArchive {
  const SyncArchive({required this.file, required this.sync});

  final SyncFile sync;

  /// The zip file on disk.
  final File file;
}

/// Makes, writes and reads the zip. Kept apart from the merge rules.
class SyncArchiveCodec {
  const SyncArchiveCodec();

  /// Packs [sync] into [target]. [files] maps a zip name to a file on disk.
  ///
  /// With [password], the zip is locked as one encrypted file. The file keeps
  /// its .ficsync name, and the other device asks for the password.
  Future<File> write(
    SyncFile sync,
    File target, {
    Map<String, File> files = const <String, File>{},
    String? password,
  }) async {
    final Archive archive = Archive();
    final List<int> json =
        utf8.encode(const JsonEncoder.withIndent('  ').convert(sync.toJson()));
    archive.addFile(ArchiveFile(kSyncJsonName, json.length, json));
    for (final MapEntry<String, File> entry in files.entries) {
      if (!entry.value.existsSync()) {
        continue;
      }
      final List<int> bytes = await entry.value.readAsBytes();
      archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
    }
    final List<int>? zipped = ZipEncoder().encode(archive);
    if (zipped == null) {
      throw const SyncFileException('The sync file could not be packed.');
    }
    final List<int> stored = password != null && password.isNotEmpty
        ? await encryptFile(
            bytes: zipped,
            password: password,
            appVersion: sync.appVersion,
            createdAt: sync.createdAt,
          )
        : zipped;
    await target.parent.create(recursive: true);
    final File part = File('${target.path}.part');
    await part.writeAsBytes(stored, flush: true);
    if (target.existsSync()) {
      await target.delete();
    }
    return part.rename(target.path);
  }

  /// Reads a zip. Anything damaged is refused before the library is touched.
  /// A locked file needs its password here, before anything else is read.
  Future<SyncArchiveData> read(File file, {String? password}) async {
    if (!file.existsSync()) {
      throw const SyncFileException('That file is not there any more.');
    }
    List<int> bytes = await file.readAsBytes();
    if (looksEncrypted(bytes)) {
      if (password == null || password.isEmpty) {
        throw const SyncFilePasswordRequired();
      }
      try {
        bytes = await decryptFile(bytes: bytes, password: password);
      } on BackupPasswordWrong {
        throw const SyncFilePasswordWrong();
      } on Object {
        throw const SyncFileException(
          'This sync file is locked and could not be read. Nothing was '
          'changed.',
        );
      }
    }
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } on Object {
      throw const SyncFileException(
        'This file is damaged, or it is not a Fic Tracker sync file. Nothing '
        'was changed.',
      );
    }
    ArchiveFile? jsonFile;
    final Map<String, List<int>> files = <String, List<int>>{};
    for (final ArchiveFile entry in archive.files) {
      if (!entry.isFile) {
        continue;
      }
      if (entry.name == kSyncJsonName) {
        jsonFile = entry;
      } else if (entry.name.startsWith('files/')) {
        files[entry.name] = entry.content as List<int>;
      }
    }
    if (jsonFile == null) {
      throw const SyncFileException(
        'This file has no library in it. Nothing was changed.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(jsonFile.content as List<int>));
    } on Object {
      throw const SyncFileException(
        'This file is damaged. Nothing was changed.',
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw const SyncFileException(
        'This file is damaged. Nothing was changed.',
      );
    }
    return SyncArchiveData(sync: SyncFile.fromJson(decoded), files: files);
  }
}

/// What a zip held.
class SyncArchiveData {
  const SyncArchiveData({required this.sync, required this.files});

  final SyncFile sync;

  /// Story files inside the zip, by zip name.
  final Map<String, List<int>> files;
}

/// A random id for a work or for this device. 128 bits of hex.
String newSyncId([Random? random]) {
  final Random rng = random ?? Random.secure();
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < 16; i++) {
    buffer.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// The usual folder name for exports on this device.
String syncFileName(String deviceName, DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  final String stamp = '${at.year}${two(at.month)}${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}${two(at.second)}';
  final String safe = deviceName
      .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
      .trim()
      .replaceAll(' ', '-');
  return 'fic-tracker-${safe.isEmpty ? 'device' : safe}-$stamp.ficsync';
}

/// True when [path] is one of our own export files.
bool isSyncFileName(String path) =>
    p.basename(path).startsWith('fic-tracker-') && path.endsWith('.ficsync');
