/// The pieces of a download: what to fetch, where it goes and how it went.
///
/// Rules from MASTER_PROMPT.md that shape these types:
/// - a newer copy never overwrites an older one, so every saved file is a row;
/// - a queue keeps its place after the app closes, so a job is a row too;
/// - auto-download and the offline queue are off until I turn them on.
library;

import 'dart:convert';

import '../models/enums.dart';

/// Why a download was asked for. Saved with the job, for the summary.
enum DownloadSource {
  single('One work'),
  mass('Mass download'),
  autoNew('Auto-download of new bookmarks'),
  autoUpdated('Auto-download of updated works'),
  offlineQueue('Offline queue'),
  retry('Retry failed');

  const DownloadSource(this.label);

  final String label;

  static DownloadSource fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    for (final DownloadSource source in DownloadSource.values) {
      if (source.name == text) {
        return source;
      }
    }
    return DownloadSource.single;
  }
}

/// How far a mass download got. Saved so the queue can pick up again.
enum DownloadJobState {
  queued('Waiting'),
  running('Running'),
  paused('Paused'),
  done('Done'),
  cancelled('Cancelled'),
  failed('Stopped by a problem');

  const DownloadJobState(this.label);

  final String label;

  static DownloadJobState fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    for (final DownloadJobState state in DownloadJobState.values) {
      if (state.name == text) {
        return state;
      }
    }
    return DownloadJobState.queued;
  }

  bool get isOpen =>
      this == DownloadJobState.queued ||
      this == DownloadJobState.running ||
      this == DownloadJobState.paused;
}

/// One work and one file type inside a job.
enum DownloadItemState {
  queued('Waiting'),
  done('Saved'),
  failed('Failed'),
  skipped('Skipped');

  const DownloadItemState(this.label);

  final String label;

  static DownloadItemState fromDb(Object? value) {
    final String text = value?.toString() ?? '';
    for (final DownloadItemState state in DownloadItemState.values) {
      if (state.name == text) {
        return state;
      }
    }
    return DownloadItemState.queued;
  }
}

/// My download choices. They are remembered between runs.
class DownloadSettings {
  const DownloadSettings({
    this.formats = const <DownloadFormat>[DownloadFormat.epub],
    this.folder = '',
    this.skipCurrent = true,
    this.autoDownloadNew = false,
    this.autoDownloadUpdated = false,
    this.offlineQueueOn = false,
    this.offlineQueueCount = 3,
    this.wifiOnly = false,
  });

  /// The file types I last chose. At least one is always kept.
  final List<DownloadFormat> formats;

  /// Where my files go. Empty means the app's own downloads folder.
  final String folder;

  /// Skip works whose current file is up to date.
  final bool skipCurrent;

  /// Off until I turn it on: download each new bookmark.
  final bool autoDownloadNew;

  /// Off until I turn it on: download a work again when it gains chapters.
  final bool autoDownloadUpdated;

  /// Off until I turn it on: keep my next few To Be Read stories on the device.
  final bool offlineQueueOn;

  /// How many To Be Read stories the offline queue keeps.
  final int offlineQueueCount;

  /// Only download while on Wi-Fi.
  final bool wifiOnly;

  DownloadSettings copyWith({
    List<DownloadFormat>? formats,
    String? folder,
    bool? skipCurrent,
    bool? autoDownloadNew,
    bool? autoDownloadUpdated,
    bool? offlineQueueOn,
    int? offlineQueueCount,
    bool? wifiOnly,
  }) {
    return DownloadSettings(
      formats: formats ?? this.formats,
      folder: folder ?? this.folder,
      skipCurrent: skipCurrent ?? this.skipCurrent,
      autoDownloadNew: autoDownloadNew ?? this.autoDownloadNew,
      autoDownloadUpdated: autoDownloadUpdated ?? this.autoDownloadUpdated,
      offlineQueueOn: offlineQueueOn ?? this.offlineQueueOn,
      offlineQueueCount: offlineQueueCount ?? this.offlineQueueCount,
      wifiOnly: wifiOnly ?? this.wifiOnly,
    );
  }

  String encode() => encodeDownloadSettings(this);

  static DownloadSettings decode(String? raw) => decodeDownloadSettings(raw);
}

/// One saved file. Old copies stay: only the newest is the current file.
class DownloadRecord {
  const DownloadRecord({
    this.id,
    required this.workId,
    required this.filePath,
    required this.format,
    required this.sizeBytes,
    required this.downloadedAt,
    this.sha256,
    this.isCurrent = true,
    this.chaptersAtDownload,
    this.wordsAtDownload,
    this.note,
  });

  final int? id;
  final int workId;
  final String filePath;
  final DownloadFormat format;
  final int sizeBytes;
  final DateTime downloadedAt;
  final String? sha256;

  /// True for the newest copy of this work.
  final bool isCurrent;

  /// Chapters posted when this copy was saved, for the "outdated" check.
  final int? chaptersAtDownload;

  /// Words when this copy was saved, for the "outdated" check.
  final int? wordsAtDownload;

  /// A short note, for example "Linked from my own folder".
  final String? note;

  DownloadRecord copyWith({
    int? id,
    String? filePath,
    int? sizeBytes,
    String? sha256,
    bool? isCurrent,
    String? note,
  }) {
    return DownloadRecord(
      id: id ?? this.id,
      workId: workId,
      filePath: filePath ?? this.filePath,
      format: format,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      downloadedAt: downloadedAt,
      sha256: sha256 ?? this.sha256,
      isCurrent: isCurrent ?? this.isCurrent,
      chaptersAtDownload: chaptersAtDownload,
      wordsAtDownload: wordsAtDownload,
      note: note ?? this.note,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      if (id != null) 'id': id,
      'work_id': workId,
      'file_path': filePath,
      'format': format.dbValue,
      'size_bytes': sizeBytes,
      'sha256': sha256,
      'downloaded_at': downloadedAt.toUtc().millisecondsSinceEpoch,
      'is_current': isCurrent ? 1 : 0,
      'chapters_at_download': chaptersAtDownload,
      'words_at_download': wordsAtDownload,
      'note': note,
    };
  }

  static DateTime _date(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  static int? _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static DownloadRecord fromMap(Map<String, Object?> map) {
    return DownloadRecord(
      id: _int(map['id']),
      workId: _int(map['work_id']) ?? 0,
      filePath: (map['file_path'] as String?) ?? '',
      format: DownloadFormat.fromDb(map['format']) ?? DownloadFormat.other,
      sizeBytes: _int(map['size_bytes']) ?? 0,
      downloadedAt: _date(map['downloaded_at']),
      sha256: map['sha256'] as String?,
      isCurrent: map['is_current'] == 1 || map['is_current'] == true,
      chaptersAtDownload: _int(map['chapters_at_download']),
      wordsAtDownload: _int(map['words_at_download']),
      note: map['note'] as String?,
    );
  }
}

/// One mass download run.
class DownloadJob {
  const DownloadJob({
    this.id,
    required this.kind,
    required this.state,
    required this.createdAt,
    required this.formats,
    this.startedAt,
    this.finishedAt,
    this.folder,
    this.total = 0,
    this.done = 0,
    this.failed = 0,
    this.skipped = 0,
    this.error,
  });

  final int? id;
  final DownloadSource kind;
  final DownloadJobState state;
  final DateTime createdAt;
  final List<DownloadFormat> formats;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final String? folder;
  final int total;
  final int done;
  final int failed;
  final int skipped;
  final String? error;

  int get finished => done + failed + skipped;

  double get fraction => total == 0 ? 0 : (finished / total).clamp(0.0, 1.0);

  DownloadJob copyWith({
    DownloadJobState? state,
    DateTime? startedAt,
    DateTime? finishedAt,
    int? total,
    int? done,
    int? failed,
    int? skipped,
    String? error,
  }) {
    return DownloadJob(
      id: id,
      kind: kind,
      state: state ?? this.state,
      createdAt: createdAt,
      formats: formats,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      folder: folder,
      total: total ?? this.total,
      done: done ?? this.done,
      failed: failed ?? this.failed,
      skipped: skipped ?? this.skipped,
      error: error ?? this.error,
    );
  }

  static List<DownloadFormat> _formats(Object? value) {
    final List<DownloadFormat> parsed = <DownloadFormat>[];
    for (final String part in (value?.toString() ?? '').split(',')) {
      final DownloadFormat? format = DownloadFormat.fromDb(part.trim());
      if (format != null) {
        parsed.add(format);
      }
    }
    return parsed.isEmpty
        ? const <DownloadFormat>[DownloadFormat.epub]
        : parsed;
  }

  static DateTime? _date(Object? value) {
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    return null;
  }

  static DownloadJob fromMap(Map<String, Object?> map) {
    return DownloadJob(
      id: map['id'] is int ? map['id']! as int : null,
      kind: DownloadSource.fromDb(map['kind']),
      state: DownloadJobState.fromDb(map['state']),
      createdAt: _date(map['created_at']) ?? DateTime.now(),
      formats: _formats(map['formats']),
      startedAt: _date(map['started_at']),
      finishedAt: _date(map['finished_at']),
      folder: map['folder'] as String?,
      total: (map['total'] as num?)?.toInt() ?? 0,
      done: (map['done'] as num?)?.toInt() ?? 0,
      failed: (map['failed'] as num?)?.toInt() ?? 0,
      skipped: (map['skipped'] as num?)?.toInt() ?? 0,
      error: map['error'] as String?,
    );
  }
}

/// One work and file type inside a job.
class DownloadJobItem {
  const DownloadJobItem({
    this.id,
    required this.jobId,
    required this.workId,
    required this.format,
    required this.state,
    this.filePath,
    this.error,
  });

  final int? id;
  final int jobId;
  final int workId;
  final DownloadFormat format;
  final DownloadItemState state;
  final String? filePath;
  final String? error;

  static int? _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  static DownloadJobItem fromMap(Map<String, Object?> map) {
    return DownloadJobItem(
      id: _int(map['id']),
      jobId: _int(map['job_id']) ?? 0,
      workId: _int(map['work_id']) ?? 0,
      format: DownloadFormat.fromDb(map['format']) ?? DownloadFormat.epub,
      state: DownloadItemState.fromDb(map['state']),
      filePath: map['file_path'] as String?,
      error: map['error'] as String?,
    );
  }
}

/// What the screen shows while a queue runs.
class DownloadProgress {
  const DownloadProgress({
    required this.message,
    this.done = 0,
    this.total = 0,
    this.failed = 0,
    this.skipped = 0,
    this.isRunning = false,
    this.isPaused = false,
  });

  final String message;
  final int done;
  final int total;
  final int failed;
  final int skipped;
  final bool isRunning;
  final bool isPaused;

  double get fraction =>
      total == 0 ? 0 : ((done + failed + skipped) / total).clamp(0.0, 1.0);
}

/// The result of one download.
class DownloadResult {
  const DownloadResult({
    required this.workId,
    required this.format,
    this.record,
    this.skipped = false,
    this.error,
    this.chapterNotices = 0,
  });

  final int workId;
  final DownloadFormat format;
  final DownloadRecord? record;

  /// True when a newer file was not needed.
  final bool skipped;

  /// What went wrong, in plain words. Null on success.
  final String? error;

  /// How many chapter-change notices this file produced.
  final int chapterNotices;

  bool get ok => error == null;
}

/// How a saved file measures against the work on AO3.
enum FileState {
  current('Up to date'),
  outdated('Outdated: AO3 has a newer version'),
  missing('Missing from this device'),
  unknown('Not checked');

  const FileState(this.label);

  final String label;
}

/// One saved file with the checks the screen shows.
class DownloadCheck {
  const DownloadCheck({
    required this.record,
    required this.state,
    this.workTitle = '',
  });

  final DownloadRecord record;
  final FileState state;
  final String workTitle;
}

/// How much space my files use.
class StorageSummary {
  const StorageSummary({
    required this.totalBytes,
    required this.fileCount,
    required this.oldCopyCount,
    required this.worksWithFiles,
    required this.records,
  });

  final int totalBytes;
  final int fileCount;

  /// Copies that are not the newest for their work.
  final int oldCopyCount;

  final int worksWithFiles;
  final List<DownloadRecord> records;
}

/// One file to send to an e-reader, with the format that device likes.
class EreaderTarget {
  const EreaderTarget({
    required this.name,
    required this.formats,
    required this.advice,
  });

  final String name;

  /// Formats this device accepts, best first.
  final List<DownloadFormat> formats;

  /// Plain words for the screen, for example how Send to Kindle works.
  final String advice;
}

const List<EreaderTarget> kEreaderTargets = <EreaderTarget>[
  EreaderTarget(
    name: 'Kindle',
    formats: <DownloadFormat>[
      DownloadFormat.epub,
      DownloadFormat.azw3,
      DownloadFormat.mobi,
      DownloadFormat.pdf,
    ],
    advice: 'A modern Kindle reads EPUB files, and it also reads the PDF files '
        'AO3 offers. Copy the file into the Kindle\'s documents folder while '
        'the Kindle is plugged in. Set the Kindle to USB file transfer first.',
  ),
  EreaderTarget(
    name: 'Kobo',
    formats: <DownloadFormat>[
      DownloadFormat.epub,
      DownloadFormat.pdf,
      DownloadFormat.html,
    ],
    advice: 'Kobo reads EPUB files best. Copy the file into the Kobo\'s '
        'documents folder while the Kobo is plugged in.',
  ),
  EreaderTarget(
    name: 'Other e-reader',
    formats: <DownloadFormat>[
      DownloadFormat.epub,
      DownloadFormat.pdf,
      DownloadFormat.txt,
    ],
    advice: 'Most e-readers read EPUB files. Copy the file into the folder '
        'your e-reader reads books from.',
  ),
];

/// How long a download queue may take, in plain words.
///
/// AO3 allows one request at a time with at least 5 seconds between them, and
/// each work needs two requests: its page, then the file. So a work takes at
/// least 10 seconds, whatever the connection is like.
String estimateDownloadTime(int works, int formats) {
  if (works <= 0) {
    return 'Nothing to download.';
  }
  final int requests = works * (1 + formats);
  final int seconds = requests * 5;
  final String span;
  if (seconds < 90) {
    span = 'about ${seconds < 10 ? 10 : seconds} seconds';
  } else if (seconds < 3600) {
    span = 'about ${(seconds / 60).ceil()} minutes';
  } else {
    span = 'about ${(seconds / 3600).toStringAsFixed(1)} hours';
  }
  return '$works ${works == 1 ? 'work' : 'works'} in $span. AO3 takes one '
      'request at a time, at least 5 seconds apart.';
}

/// A short size in plain words, for example "2.4 MB".
String sizeLabel(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Reads back what [DownloadSettings.encode] wrote. Bad data gives the
/// defaults, so a damaged setting never stops a download.
DownloadSettings decodeDownloadSettings(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const DownloadSettings();
  }
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return const DownloadSettings();
    }
    final List<DownloadFormat> formats = <DownloadFormat>[];
    final Object? rawFormats = decoded['formats'];
    if (rawFormats is List) {
      for (final Object? value in rawFormats) {
        final DownloadFormat? format = DownloadFormat.fromDb(value);
        if (format != null && !formats.contains(format)) {
          formats.add(format);
        }
      }
    }
    final int count = (decoded['offlineQueueCount'] as num?)?.toInt() ?? 3;
    return DownloadSettings(
      formats: formats.isEmpty
          ? const <DownloadFormat>[DownloadFormat.epub]
          : formats,
      folder: (decoded['folder'] as String?) ?? '',
      skipCurrent: decoded['skipCurrent'] != false,
      autoDownloadNew: decoded['autoDownloadNew'] == true,
      autoDownloadUpdated: decoded['autoDownloadUpdated'] == true,
      offlineQueueOn: decoded['offlineQueueOn'] == true,
      offlineQueueCount: count < 1 ? 1 : (count > 20 ? 20 : count),
      wifiOnly: decoded['wifiOnly'] == true,
    );
  } on Object {
    return const DownloadSettings();
  }
}

/// Writes my choices as one line of JSON, ready for the settings table.
String encodeDownloadSettings(DownloadSettings settings) {
  return jsonEncode(<String, Object?>{
    'formats': <String>[
      for (final DownloadFormat format in settings.formats) format.name,
    ],
    'folder': settings.folder,
    'skipCurrent': settings.skipCurrent,
    'autoDownloadNew': settings.autoDownloadNew,
    'autoDownloadUpdated': settings.autoDownloadUpdated,
    'offlineQueueOn': settings.offlineQueueOn,
    'offlineQueueCount': settings.offlineQueueCount,
    'wifiOnly': settings.wifiOnly,
  });
}
