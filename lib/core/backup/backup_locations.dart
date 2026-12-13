/// Where backup files are saved.
///
/// The list is one small JSON file in the profile's own folder, next to the
/// library. It is deliberately not in the library database: a folder path, or
/// an Android folder grant, must never enter a backup or a sync file.
///
/// This is only storage for backup files. Nothing is merged, nothing is
/// downloaded, and the app reads a location only when I choose a file to
/// restore.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// What kind of place a location is.
enum BackupPlace {
  /// The app's own backup folder. Always present, always writes.
  device,

  /// A folder on this machine. Any folder will do, including one that the
  /// Google Drive, OneDrive or Dropbox app keeps in step with the cloud.
  folder,

  /// A folder chosen with Android's own picker. The app keeps the permission,
  /// so a scheduled backup can be written there later.
  androidFolder,
}

/// One place where backups are saved.
class BackupLocation {
  const BackupLocation({
    required this.id,
    required this.name,
    required this.kind,
    this.path,
    this.treeUri,
    this.keepCount = 10,
    this.enabled = true,
    this.lastSuccessAt,
    this.lastFailureAt,
    this.lastError,
    this.failures = 0,
  });

  /// The built-in location. Its folder is the app's own backup folder.
  static const String deviceId = 'device';

  final String id;
  final String name;
  final BackupPlace kind;

  /// The folder, when the file system can be used directly.
  final String? path;

  /// The Android folder grant, when the system picker was used.
  final String? treeUri;

  /// How many backups to keep in this place.
  final int keepCount;

  final bool enabled;
  final DateTime? lastSuccessAt;
  final DateTime? lastFailureAt;
  final String? lastError;

  /// Failures in a row. Three asks me to look at the place.
  final int failures;

  bool get isDevice => id == deviceId;
  bool get needsAttention => failures >= 3;

  /// The place to show under the name, without a full device path when it is
  /// long. A device does not show its own folder path in a message.
  String get where {
    if (isDevice) {
      return 'App folder';
    }
    if (kind == BackupPlace.androidFolder) {
      return 'Folder chosen in the system picker';
    }
    final String? value = path;
    if (value == null || value.isEmpty) {
      return 'Folder';
    }
    return value;
  }

  BackupLocation copyWith({
    String? name,
    BackupPlace? kind,
    String? path,
    String? treeUri,
    int? keepCount,
    bool? enabled,
    DateTime? lastSuccessAt,
    DateTime? lastFailureAt,
    String? lastError,
    int? failures,
    bool clearError = false,
  }) {
    return BackupLocation(
      id: id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      path: path ?? this.path,
      treeUri: treeUri ?? this.treeUri,
      keepCount: keepCount ?? this.keepCount,
      enabled: enabled ?? this.enabled,
      lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
      lastFailureAt: lastFailureAt ?? this.lastFailureAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
      failures: failures ?? this.failures,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'kind': kind.name,
        if (path != null) 'path': path,
        if (treeUri != null) 'treeUri': treeUri,
        'keepCount': keepCount,
        'enabled': enabled,
        if (lastSuccessAt != null)
          'lastSuccessAt': lastSuccessAt!.toUtc().toIso8601String(),
        if (lastFailureAt != null)
          'lastFailureAt': lastFailureAt!.toUtc().toIso8601String(),
        if (lastError != null) 'lastError': lastError,
        'failures': failures,
      };

  static BackupLocation? fromJson(Object? value, {bool device = false}) {
    if (value is! Map) {
      return null;
    }
    final String id = '${value['id'] ?? ''}'.trim();
    final String name = '${value['name'] ?? ''}'.trim();
    if (id.isEmpty || name.isEmpty) {
      return null;
    }
    final BackupPlace kind = device
        ? BackupPlace.device
        : BackupPlace.values
                .where((BackupPlace place) => place.name == value['kind'])
                .firstOrNull ??
            BackupPlace.folder;
    return BackupLocation(
      id: id,
      name: name,
      kind: kind,
      path: value['path'] as String?,
      treeUri: value['treeUri'] as String?,
      keepCount: _clampKeep((value['keepCount'] as num?)?.toInt() ?? 10),
      enabled: value['enabled'] is bool ? value['enabled']! as bool : true,
      lastSuccessAt:
          DateTime.tryParse('${value['lastSuccessAt'] ?? ''}')?.toLocal(),
      lastFailureAt:
          DateTime.tryParse('${value['lastFailureAt'] ?? ''}')?.toLocal(),
      lastError: value['lastError'] as String?,
      failures: (value['failures'] as num?)?.toInt() ?? 0,
    );
  }

  static int _clampKeep(int value) =>
      value < 1 ? 1 : (value > 100 ? 100 : value);
}

/// The location list for one profile.
class BackupLocationStore {
  BackupLocationStore(
      {required this.rootFolder, this.fileName = 'backup-locations.json'});

  final String rootFolder;
  final String fileName;

  String get filePath => p.join(rootFolder, fileName);

  /// The built-in device location, with [keepCount] from the old setting.
  BackupLocation device([int keepCount = 10]) => BackupLocation(
        id: BackupLocation.deviceId,
        name: 'This device',
        kind: BackupPlace.device,
        keepCount: BackupLocation._clampKeep(keepCount),
      );

  /// Every location, the device one first. A file that cannot be read gives
  /// only the device location, so a backup can always be made.
  Future<List<BackupLocation>> load({int deviceKeepCount = 10}) async {
    final BackupLocation builtIn = device(deviceKeepCount);
    final File file = File(filePath);
    if (!file.existsSync()) {
      return <BackupLocation>[builtIn];
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) {
        return <BackupLocation>[builtIn];
      }
      final List<BackupLocation> found = <BackupLocation>[];
      BackupLocation? savedDevice;
      for (final Object? item in decoded) {
        final bool isDevice =
            item is Map && '${item['id'] ?? ''}' == BackupLocation.deviceId;
        final BackupLocation? place =
            BackupLocation.fromJson(item, device: isDevice);
        if (place == null) {
          continue;
        }
        if (isDevice) {
          savedDevice = place;
        } else {
          found.add(place);
        }
      }
      final BackupLocation devicePlace = savedDevice == null
          ? builtIn
          : BackupLocation(
              id: builtIn.id,
              name: builtIn.name,
              kind: BackupPlace.device,
              keepCount: savedDevice.keepCount,
              enabled: savedDevice.enabled,
              lastSuccessAt: savedDevice.lastSuccessAt,
              lastFailureAt: savedDevice.lastFailureAt,
              lastError: savedDevice.lastError,
              failures: savedDevice.failures,
            );
      return <BackupLocation>[devicePlace, ...found];
    } on Object {
      return <BackupLocation>[builtIn];
    }
  }

  Future<void> save(List<BackupLocation> locations) async {
    await Directory(rootFolder).create(recursive: true);
    final String text = const JsonEncoder.withIndent('  ').convert(
      <Map<String, Object?>>[
        for (final BackupLocation location in locations) location.toJson(),
      ],
    );
    final File temp = File('$filePath.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(filePath);
  }

  /// Adds a place. A new place always gets a fresh id.
  Future<BackupLocation> add({
    required String name,
    required BackupPlace kind,
    String? path,
    String? treeUri,
    int keepCount = 10,
    int deviceKeepCount = 10,
  }) async {
    final List<BackupLocation> all =
        await load(deviceKeepCount: deviceKeepCount);
    final BackupLocation place = BackupLocation(
      id: _newId(),
      name: name.trim().isEmpty ? 'Backup folder' : name.trim(),
      kind: kind,
      path: path,
      treeUri: treeUri,
      keepCount: BackupLocation._clampKeep(keepCount),
    );
    await save(<BackupLocation>[...all, place]);
    return place;
  }

  Future<void> update(BackupLocation place) async {
    final List<BackupLocation> all = await load();
    await save(<BackupLocation>[
      for (final BackupLocation item in all) item.id == place.id ? place : item,
    ]);
  }

  Future<void> remove(String id) async {
    if (id == BackupLocation.deviceId) {
      return;
    }
    final List<BackupLocation> all = await load();
    await save(
      all.where((BackupLocation place) => place.id != id).toList(),
    );
  }

  Future<void> markSuccess(String id, DateTime at) async {
    final List<BackupLocation> all = await load();
    await save(<BackupLocation>[
      for (final BackupLocation place in all)
        place.id == id
            ? place.copyWith(
                lastSuccessAt: at,
                failures: 0,
                clearError: true,
              )
            : place,
    ]);
  }

  Future<void> markFailure(String id, String error, DateTime at) async {
    final List<BackupLocation> all = await load();
    await save(<BackupLocation>[
      for (final BackupLocation place in all)
        place.id == id
            ? place.copyWith(
                lastFailureAt: at,
                lastError: error,
                failures: place.failures + 1,
              )
            : place,
    ]);
  }

  static String _newId() {
    final Random random = Random.secure();
    final StringBuffer out = StringBuffer('loc-');
    for (int i = 0; i < 6; i++) {
      out.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }
}
