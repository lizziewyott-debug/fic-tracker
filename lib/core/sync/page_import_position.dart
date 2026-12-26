/// Where a bookmark import left off, and how to continue it safely.
///
/// The page number alone is not enough: a new bookmark on AO3 moves older
/// bookmarks onto later pages. This saves the last bookmark reached by its AO3
/// bookmark ID and date, the page it was on, the page count at the time, the
/// fixed sort order and the date of the run. Each source keeps its own record,
/// and the records live in the settings table so a backup keeps them. Sync
/// files never carry them.
library;

import 'dart:convert';

import '../db/dao/settings_dao.dart';

/// Imports always read bookmarks in this one order, so pages stay stable.
const String kImportSortColumn = 'created_at';
const String kImportSortDirection = 'desc';

/// The sort order written into every saved position.
const String kImportSortOrder = '$kImportSortColumn:$kImportSortDirection';

/// Every saved position uses this settings key prefix.
const String kImportPositionPrefix = 'import.position.';

/// The number of seconds the estimate uses for one AO3 request.
const int kEstimateSecondsPerRequest = 5;

class ImportPosition {
  const ImportPosition({
    required this.sourceKey,
    this.lastBookmarkId,
    this.lastBookmarkDate,
    this.lastPage = 0,
    this.totalPages,
    this.runDate,
    this.chunkStartPage,
    this.finished = false,
    this.completePass = true,
    this.topPending = false,
    this.topPage = 0,
    this.topLastBookmarkId,
    this.topSeenIds = const <String>[],
    this.pagesImported = 0,
  });

  /// Which list this position belongs to. Examples: "own",
  /// "user:name", "pseud:name/pseud", "saved:...".
  final String sourceKey;

  /// The last AO3 bookmark reached in the main import.
  final String? lastBookmarkId;
  final DateTime? lastBookmarkDate;

  /// The page where [lastBookmarkId] was reached.
  final int lastPage;

  /// AO3's page count when the position was saved.
  final int? totalPages;

  /// The date of the run that wrote this position.
  final DateTime? runDate;

  /// The first page imported in the latest chunk, for the progress line.
  final int? chunkStartPage;

  /// True when the last page of the list was reached.
  final bool finished;

  /// False after "Jump to page N", because pages before N were not read.
  /// Missing-bookmark checks only run when this is true and [finished] is true.
  final bool completePass;

  /// True while the top-of-list check for new bookmarks is not finished.
  final bool topPending;
  final int topPage;
  final String? topLastBookmarkId;

  /// Bookmark IDs already saved during the current top-of-list check. They
  /// are new bookmarks, not bookmarks from an earlier import, so the top check
  /// must not stop at them.
  final List<String> topSeenIds;

  /// How many pages this import series has imported so far.
  final int pagesImported;

  bool get started =>
      lastPage > 0 || topPending || topSeenIds.isNotEmpty || finished;

  int get pagesLeft {
    if (finished) {
      return 0;
    }
    final int? total = totalPages;
    if (total == null) {
      return 0;
    }
    final int left = total - lastPage;
    return left < 0 ? 0 : left;
  }

  bool get hasRemaining {
    if (finished) {
      return false;
    }
    if (topPending) {
      return true;
    }
    if (!started) {
      return false;
    }
    if (lastBookmarkId == null && lastPage <= 0) {
      return true;
    }
    final int? total = totalPages;
    if (total == null) {
      return true;
    }
    return lastPage < total;
  }

  ImportPosition copyWith({
    String? sourceKey,
    String? lastBookmarkId,
    bool clearLastBookmarkId = false,
    DateTime? lastBookmarkDate,
    bool clearLastBookmarkDate = false,
    int? lastPage,
    int? totalPages,
    bool clearTotalPages = false,
    DateTime? runDate,
    int? chunkStartPage,
    bool clearChunkStartPage = false,
    bool? finished,
    bool? completePass,
    bool? topPending,
    int? topPage,
    String? topLastBookmarkId,
    bool clearTopLastBookmarkId = false,
    List<String>? topSeenIds,
    int? pagesImported,
  }) {
    return ImportPosition(
      sourceKey: sourceKey ?? this.sourceKey,
      lastBookmarkId:
          clearLastBookmarkId ? null : (lastBookmarkId ?? this.lastBookmarkId),
      lastBookmarkDate: clearLastBookmarkDate
          ? null
          : (lastBookmarkDate ?? this.lastBookmarkDate),
      lastPage: lastPage ?? this.lastPage,
      totalPages: clearTotalPages ? null : (totalPages ?? this.totalPages),
      runDate: runDate ?? this.runDate,
      chunkStartPage:
          clearChunkStartPage ? null : (chunkStartPage ?? this.chunkStartPage),
      finished: finished ?? this.finished,
      completePass: completePass ?? this.completePass,
      topPending: topPending ?? this.topPending,
      topPage: topPage ?? this.topPage,
      topLastBookmarkId: clearTopLastBookmarkId
          ? null
          : (topLastBookmarkId ?? this.topLastBookmarkId),
      topSeenIds: topSeenIds ?? this.topSeenIds,
      pagesImported: pagesImported ?? this.pagesImported,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'sourceKey': sourceKey,
        'lastBookmarkId': lastBookmarkId,
        if (lastBookmarkDate != null)
          'lastBookmarkDate': lastBookmarkDate!.toUtc().toIso8601String(),
        'lastPage': lastPage,
        'totalPages': totalPages,
        'sortOrder': kImportSortOrder,
        if (runDate != null) 'runDate': runDate!.toUtc().toIso8601String(),
        'chunkStartPage': chunkStartPage,
        'finished': finished,
        'completePass': completePass,
        'topPending': topPending,
        'topPage': topPage,
        'topLastBookmarkId': topLastBookmarkId,
        'topSeenIds': topSeenIds,
        'pagesImported': pagesImported,
      };

  static ImportPosition? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final String source = '${raw['sourceKey'] ?? ''}'.trim();
    if (source.isEmpty) {
      return null;
    }
    if ('${raw['sortOrder'] ?? ''}' != kImportSortOrder) {
      return null;
    }
    int asInt(Object? value, {int fallback = 0}) =>
        value is num ? value.toInt() : fallback;
    final int lastPage = asInt(raw['lastPage']);
    final int total = asInt(raw['totalPages']);
    if (lastPage < 0 || total < 0) {
      return null;
    }
    final String? lastId = _clean(raw['lastBookmarkId']);
    if (lastId != null && lastPage <= 0) {
      return null;
    }
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    final Object? rawSeen = raw['topSeenIds'];
    return ImportPosition(
      sourceKey: source,
      lastBookmarkId: lastId,
      lastBookmarkDate: date(raw['lastBookmarkDate']),
      lastPage: lastPage,
      totalPages: total > 0 ? total : null,
      runDate: date(raw['runDate']),
      chunkStartPage: raw['chunkStartPage'] is num
          ? (raw['chunkStartPage'] as num).toInt()
          : null,
      finished: raw['finished'] == true,
      completePass: raw['completePass'] != false,
      topPending: raw['topPending'] == true,
      topPage: asInt(raw['topPage']),
      topLastBookmarkId: _clean(raw['topLastBookmarkId']),
      topSeenIds: <String>[
        if (rawSeen is List)
          for (final Object? item in rawSeen)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      ],
      pagesImported: asInt(raw['pagesImported']),
    );
  }

  static String? _clean(Object? value) {
    if (value is! String) {
      return null;
    }
    final String text = value.trim();
    return text.isEmpty ? null : text;
  }

  String encode() => jsonEncode(toJson());
}

/// Keeps one saved position per source in the settings table.
class ImportPositionStore {
  ImportPositionStore(this._settings);

  final SettingsDao _settings;

  static String keyFor(String sourceKey) =>
      '$kImportPositionPrefix${Uri.encodeComponent(sourceKey)}';

  Future<ImportPosition?> load(String sourceKey) async {
    try {
      final String? raw = await _settings.read(keyFor(sourceKey));
      if (raw == null || raw.trim().isEmpty) {
        return null;
      }
      final ImportPosition? parsed = ImportPosition.fromJson(jsonDecode(raw));
      if (parsed == null || parsed.sourceKey != sourceKey) {
        return null;
      }
      return parsed;
    } on Object {
      return null;
    }
  }

  Future<void> save(ImportPosition value) =>
      _settings.write(keyFor(value.sourceKey), value.encode());

  Future<void> clear(String sourceKey) => _settings.remove(keyFor(sourceKey));

  /// Every readable position, newest first.
  Future<List<ImportPosition>> loadAll() async {
    try {
      final Map<String, String> all = await _settings.readAll();
      final List<ImportPosition> found = <ImportPosition>[];
      for (final MapEntry<String, String> entry in all.entries) {
        if (!entry.key.startsWith(kImportPositionPrefix)) {
          continue;
        }
        final Object? decoded = jsonDecode(entry.value);
        final ImportPosition? position = ImportPosition.fromJson(decoded);
        if (position != null && keyFor(position.sourceKey) == entry.key) {
          found.add(position);
        }
      }
      found.sort((ImportPosition a, ImportPosition b) {
        final DateTime da = a.runDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final DateTime db = b.runDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });
      return found;
    } on Object {
      return const <ImportPosition>[];
    }
  }

  /// The unfinished position for my own bookmarks, if there is one.
  Future<ImportPosition?> loadOwnPending() async {
    for (final ImportPosition position in await loadAll()) {
      if (position.sourceKey == 'own' && position.hasRemaining) {
        return position;
      }
    }
    return null;
  }
}

/// The pages a run with [pagesPerImport] (0 means All) will read, when known.
int? importPagesForRun({
  required int pagesPerImport,
  int? totalPages,
  int? lastPage,
}) {
  if (pagesPerImport <= 0) {
    if (totalPages == null) {
      return null;
    }
    final int left = totalPages - (lastPage ?? 0);
    return left < 0 ? 0 : left;
  }
  if (totalPages == null) {
    return pagesPerImport;
  }
  final int left = totalPages - (lastPage ?? 0);
  if (left <= 0) {
    return 0;
  }
  return pagesPerImport < left ? pagesPerImport : left;
}

/// A plain time estimate for a number of AO3 page requests.
Duration importEstimateForPages(int pages) =>
    Duration(seconds: pages * kEstimateSecondsPerRequest);

/// "About 50 seconds" or "About 2 minutes", for the estimate line.
String formatImportEstimate(Duration duration) {
  final int seconds = duration.inSeconds;
  if (seconds < 60) {
    return 'about $seconds second${seconds == 1 ? '' : 's'}';
  }
  final int minutes = (seconds / 60).round();
  return 'about $minutes minute${minutes == 1 ? '' : 's'}';
}
