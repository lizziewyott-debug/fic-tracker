/// Looks for, downloads and checks a newer Fic Tracker.
///
/// The app asks GitHub for its newest release and nothing else: the same public
/// page a browser would open. No account is needed, and no information about me
/// or my library is sent.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../i18n/strings.dart';

/// Where new versions are published.
class UpdateSource {
  const UpdateSource({
    this.owner = 'lizziewyott-debug',
    this.repo = 'fic-tracker',
  });

  final String owner;
  final String repo;

  Uri get latestRelease => Uri.parse(
        'https://api.github.com/repos/$owner/$repo/releases/latest',
      );

  /// Every release, newest first. Used only when the beta channel is on: this
  /// list holds pre-releases, which `/releases/latest` leaves out.
  Uri get allReleases => Uri.parse(
        'https://api.github.com/repos/$owner/$repo/releases?per_page=30',
      );
}

/// One file attached to a release.
class ReleaseFile {
  const ReleaseFile({
    required this.name,
    required this.url,
    required this.sizeBytes,
    this.digest,
  });

  final String name;
  final Uri url;
  final int sizeBytes;

  /// GitHub's own check, in the form "sha256:abcd...". Null when GitHub gave
  /// no check for the file.
  final String? digest;

  String? get sha256 {
    final String? value = digest;
    if (value == null || !value.startsWith('sha256:')) {
      return null;
    }
    return value.substring('sha256:'.length).toLowerCase();
  }
}

/// A version newer than this one, with the files for each kind of device.
class AppRelease {
  const AppRelease({
    required this.version,
    required this.notes,
    required this.pageUrl,
    this.publishedAt,
    this.windows,
    this.android,
    this.isBeta = false,
  });

  /// For example "0.6.0", with no "v".
  final String version;
  final String notes;
  final String pageUrl;
  final DateTime? publishedAt;

  /// True when GitHub marks the release as a pre-release, or when the version
  /// has a suffix such as `-beta.1`.
  final bool isBeta;

  /// The Windows installer, when the release has one.
  final ReleaseFile? windows;

  /// The Android APK, when the release has one.
  final ReleaseFile? android;

  /// The file for this device, or null when the release has none.
  ReleaseFile? get fileForThisDevice {
    if (Platform.isAndroid) {
      return android;
    }
    if (Platform.isWindows) {
      return windows;
    }
    return null;
  }

  String get versionLabel => 'Version $version';
}

/// Opens a downloaded installer. Returns null when it opened, or a plain
/// message when it did not.
typedef UpdateInstaller = Future<String?> Function(String path);

/// Something about an update that I need to read.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UpdateService {
  UpdateService({
    required this.currentVersion,
    http.Client? client,
    this.source = const UpdateSource(),
  }) : _client = client ?? http.Client();

  final String currentVersion;
  final UpdateSource source;
  final http.Client _client;

  /// The newest release, or null when this copy is already the newest or when
  /// GitHub has no release to show.
  ///
  /// [includeBeta] asks for the list of releases instead of the newest stable
  /// one, so a pre-release can be offered first. The list is read the same
  /// way, and a release that is not newer is still never offered.
  Future<AppRelease?> checkForUpdate({bool includeBeta = false}) async {
    final http.Response response;
    try {
      response = await _client.get(
        includeBeta ? source.allReleases : source.latestRelease,
        headers: const <String, String>{
          'accept': 'application/vnd.github+json',
          'user-agent': 'FicTracker',
        },
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw UpdateException(tr('error.update.timeout'));
    } on Object {
      throw UpdateException(tr('error.update.no_connection'));
    }

    // A repository with no releases, or a private one, answers 404.
    if (response.statusCode == 404) {
      return null;
    }
    if (response.statusCode != 200) {
      throw UpdateException(tr('error.update.no_release_info'));
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on Object {
      throw UpdateException(tr('error.update.bad_answer'));
    }
    if (includeBeta) {
      if (decoded is! List) {
        throw UpdateException(tr('error.update.bad_answer'));
      }
      AppRelease? newest;
      for (final Object? entry in decoded) {
        if (entry is! Map<String, Object?> || entry['draft'] == true) {
          continue;
        }
        final AppRelease? release = releaseFromJson(entry);
        if (release == null) {
          continue;
        }
        if (newest == null ||
            compareVersions(release.version, newest.version) > 0) {
          newest = release;
        }
      }
      return newest;
    }
    if (decoded is! Map<String, Object?>) {
      throw UpdateException(tr('error.update.bad_answer'));
    }
    return releaseFromJson(decoded);
  }

  /// Finds the release for one exact version, even when it is older than this
  /// copy. Used only for rolling back.
  Future<AppRelease?> releaseForVersion(String version) async {
    final http.Response response;
    try {
      response = await _client.get(
        source.allReleases,
        headers: const <String, String>{
          'accept': 'application/vnd.github+json',
          'user-agent': 'FicTracker',
        },
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw UpdateException(tr('error.update.timeout'));
    } on Object {
      throw UpdateException(tr('error.update.no_connection'));
    }
    if (response.statusCode == 404) {
      return null;
    }
    if (response.statusCode != 200) {
      throw UpdateException(tr('error.update.no_release_info'));
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on Object {
      throw UpdateException(tr('error.update.bad_answer'));
    }
    if (decoded is! List) {
      throw UpdateException(tr('error.update.bad_answer'));
    }
    for (final Object? entry in decoded) {
      if (entry is! Map<String, Object?> || entry['draft'] == true) {
        continue;
      }
      final AppRelease? release = _parseRelease(entry, onlyNewer: false);
      if (release != null && compareVersions(release.version, version) == 0) {
        return release;
      }
    }
    return null;
  }

  /// Turns one release from GitHub into what the app needs. Kept public so a
  /// saved answer can be tested without the network.
  AppRelease? releaseFromJson(Map<String, Object?> json) => _parseRelease(json);

  AppRelease? _parseRelease(Map<String, Object?> json,
      {bool onlyNewer = true}) {
    final String tag = '${json['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) {
      return null;
    }
    final String version =
        tag.startsWith('v') || tag.startsWith('V') ? tag.substring(1) : tag;
    if (onlyNewer && compareVersions(version, currentVersion) <= 0) {
      return null;
    }

    ReleaseFile? windows;
    ReleaseFile? android;
    final Object? assets = json['assets'];
    if (assets is List) {
      for (final Object? entry in assets) {
        if (entry is! Map<String, Object?>) {
          continue;
        }
        final ReleaseFile? file = _fileFromJson(entry);
        if (file == null) {
          continue;
        }
        final String name = file.name.toLowerCase();
        if (name.endsWith('.apk')) {
          android = file;
        } else if (name.endsWith('.exe')) {
          windows = file;
        }
      }
    }

    return AppRelease(
      version: version,
      notes: '${json['body'] ?? ''}'.trim(),
      pageUrl: '${json['html_url'] ?? ''}',
      publishedAt: DateTime.tryParse('${json['published_at'] ?? ''}'),
      windows: windows,
      android: android,
      isBeta: json['prerelease'] == true || version.contains('-'),
    );
  }

  ReleaseFile? _fileFromJson(Map<String, Object?> json) {
    final String name = '${json['name'] ?? ''}'.trim();
    final String url = '${json['browser_download_url'] ?? ''}'.trim();
    if (name.isEmpty || url.isEmpty) {
      return null;
    }
    final Object? size = json['size'];
    return ReleaseFile(
      name: name,
      url: Uri.parse(url),
      sizeBytes: size is int ? size : 0,
      digest: json['digest'] is String ? json['digest'] as String : null,
    );
  }

  /// Saves the file in [folder] and checks it against GitHub's own hash.
  ///
  /// A file that does not match is deleted, so a half-downloaded or changed
  /// installer can never be run.
  Future<File> download(
    ReleaseFile file, {
    required Directory folder,
    void Function(int received, int total)? onProgress,
  }) async {
    await folder.create(recursive: true);
    final File target = File(_join(folder.path, file.name));
    final File part = File('${target.path}.part');

    final http.StreamedResponse response;
    try {
      response = await _client
          .send(http.Request('GET', file.url))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw UpdateException(tr('error.update.download_start_timeout'));
    } on Object {
      throw UpdateException(tr('error.update.download_start'));
    }
    if (response.statusCode != 200) {
      throw UpdateException(tr('error.update.download_start'));
    }

    final int total =
        file.sizeBytes > 0 ? file.sizeBytes : (response.contentLength ?? 0);
    final IOSink sink = part.openWrite();
    int received = 0;
    try {
      await for (final List<int> chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } on Object {
      await sink.close();
      if (part.existsSync()) {
        await part.delete();
      }
      throw UpdateException(tr('error.update.download_stopped'));
    }
    await sink.close();

    if (total > 0 && received != total) {
      if (part.existsSync()) {
        await part.delete();
      }
      throw UpdateException(tr('error.update.incomplete'));
    }

    final String? expected = file.sha256;
    if (expected != null) {
      final Digest actual = await sha256.bind(part.openRead()).first;
      if (actual.toString().toLowerCase() != expected) {
        if (part.existsSync()) {
          await part.delete();
        }
        throw UpdateException(tr('error.update.file_hash'));
      }
    }

    if (target.existsSync()) {
      await target.delete();
    }
    return part.rename(target.path);
  }

  /// Starts the installer for the device.
  ///
  /// Windows: the installer runs quietly and starts the app again when it is
  /// done. Android: the system installer opens, and I confirm it myself.
  Future<void> startInstaller(File file) async {
    if (Platform.isWindows) {
      if (!file.path.toLowerCase().endsWith('.exe')) {
        throw UpdateException(tr('error.update.windows_missing'));
      }
      await Process.start(
        file.path,
        <String>['/SILENT', '/RESTARTAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      return;
    }
    if (Platform.isAndroid) {
      final UpdateInstaller? installer = installOpener;
      if (installer == null) {
        throw UpdateException(tr('error.update.android_no_installer'));
      }
      final String? problem = await installer(file.path);
      if (problem != null) {
        throw UpdateException(problem);
      }
      return;
    }
    throw UpdateException(tr('error.update.not_supported'));
  }

  /// Set by the app at start-up, because opening an installer is Android
  /// platform code. Tests leave it null.
  static UpdateInstaller? installOpener;

  static String _join(String folder, String name) {
    if (folder.endsWith(Platform.pathSeparator) || folder.endsWith('/')) {
      return '$folder$name';
    }
    return '$folder${Platform.pathSeparator}$name';
  }
}

/// Compares two versions like 0.5.0 and 0.6.1. A bigger number means newer.
///
/// A suffix makes a version earlier than the same version without one:
/// `1.2.0-beta.1` is newer than `1.1.0` and older than `1.2.0`. That is the
/// same order GitHub and package managers use.
int compareVersions(String a, String b) {
  final _Version left = _Version.parse(a);
  final _Version right = _Version.parse(b);
  final int length = left.numbers.length > right.numbers.length
      ? left.numbers.length
      : right.numbers.length;
  for (int i = 0; i < length; i++) {
    final int l = i < left.numbers.length ? left.numbers[i] : 0;
    final int r = i < right.numbers.length ? right.numbers[i] : 0;
    if (l != r) {
      return l.compareTo(r);
    }
  }
  final String? one = left.pre;
  final String? two = right.pre;
  if (one == null && two == null) {
    return 0;
  }
  // The version with no suffix is the finished one, so it comes later.
  if (one == null) {
    return 1;
  }
  if (two == null) {
    return -1;
  }
  return _compareSuffix(one, two);
}

class _Version {
  const _Version(this.numbers, this.pre);

  factory _Version.parse(String version) {
    final String clean = version.trim().replaceFirst(RegExp('^[vV]'), '');
    final int cut = clean.indexOf('-');
    final String core = cut < 0 ? clean : clean.substring(0, cut);
    final String? pre = cut < 0 ? null : clean.substring(cut + 1);
    return _Version(
      core.split('.').map((String part) => int.tryParse(part) ?? 0).toList(),
      pre == null || pre.isEmpty ? null : pre,
    );
  }

  final List<int> numbers;
  final String? pre;
}

/// A suffix such as `beta.2` against `beta.10` or `rc.1`.
int _compareSuffix(String a, String b) {
  final List<String> left = a.toLowerCase().split('.');
  final List<String> right = b.toLowerCase().split('.');
  final int length = left.length > right.length ? left.length : right.length;
  for (int i = 0; i < length; i++) {
    if (i >= left.length) {
      return -1;
    }
    if (i >= right.length) {
      return 1;
    }
    final int? l = int.tryParse(left[i]);
    final int? r = int.tryParse(right[i]);
    if (l != null && r != null) {
      if (l != r) {
        return l.compareTo(r);
      }
      continue;
    }
    if (l != null) {
      return -1;
    }
    if (r != null) {
      return 1;
    }
    final int order = left[i].compareTo(right[i]);
    if (order != 0) {
      return order;
    }
  }
  return 0;
}
