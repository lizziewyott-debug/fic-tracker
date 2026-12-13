/// Holds the update check, so every screen sees the same answer.
///
/// The check asks GitHub for the newest release when the app opens and once a
/// day while it runs. It can be turned off. Nothing is downloaded until I press
/// "Update now".
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../db/dao/settings_dao.dart';
import 'update_service.dart';

class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.service,
    required SettingsDao settings,
    required Directory folder,
  })  : _settings = settings,
        _folder = folder;

  static const String autoCheckKey = 'updates.autoCheck';
  static const String lastCheckKey = 'updates.lastCheckAt';
  static const String betaKey = 'updates.beta';

  /// A new check is due after this long.
  static const Duration checkEvery = Duration(hours: 24);

  /// The first check waits this long, so start-up is never slowed down.
  static const Duration firstCheckDelay = Duration(seconds: 20);

  final UpdateService service;
  final SettingsDao _settings;
  final Directory _folder;

  bool _autoCheck = true;
  bool _beta = false;
  bool _loaded = false;
  bool _checking = false;
  bool _downloading = false;
  double _progress = 0;
  String? _message;
  DateTime? _lastCheckedAt;
  AppRelease? _available;
  AppRelease? _prompt;
  Timer? _startupTimer;
  Timer? _hourly;

  bool get autoCheck => _autoCheck;

  /// Off by default. When on, the check can offer a pre-release.
  bool get beta => _beta;
  bool get checking => _checking;
  bool get downloading => _downloading;

  /// From 0 to 1 while a file downloads.
  double get progress => _progress;

  /// A plain sentence about the last check, for the settings screen.
  String? get message => _message;

  DateTime? get lastCheckedAt => _lastCheckedAt;
  AppRelease? get available => _available;

  /// Set when the app should ask me about a newer version.
  AppRelease? get prompt => _prompt;

  String get version => service.currentVersion;

  /// Reads the on/off switch and the date of the last check.
  Future<void> load() async {
    try {
      final String? saved = await _settings.read(autoCheckKey);
      _autoCheck = saved == null || saved != 'false';
      final String? beta = await _settings.read(betaKey);
      _beta = beta == 'true';
      final String? last = await _settings.read(lastCheckKey);
      _lastCheckedAt = last == null ? null : DateTime.tryParse(last);
    } on Object {
      // The defaults are safe: check once a day, and only when asked to.
    }
    _loaded = true;
    notifyListeners();
  }

  /// Turns the beta channel on or off, and remembers the choice.
  Future<void> setBeta(bool value) async {
    if (_beta == value) {
      return;
    }
    _beta = value;
    // The offer was made in the old channel, so it is not shown again.
    _available = null;
    _prompt = null;
    _message = null;
    notifyListeners();
    try {
      await _settings.write(betaKey, value ? 'true' : 'false');
    } on Object {
      // A switch that cannot be saved still works for this run.
    }
  }

  Future<void> setAutoCheck(bool value) async {
    _autoCheck = value;
    notifyListeners();
    try {
      await _settings.write(autoCheckKey, value ? 'true' : 'false');
    } on Object {
      // A switch that cannot be saved still works for this run.
    }
    start();
  }

  /// Starts the timer that checks once a day while the app runs.
  void start() {
    _startupTimer?.cancel();
    _hourly?.cancel();
    if (!_autoCheck) {
      return;
    }
    _startupTimer = Timer(firstCheckDelay, () {
      if (_autoCheck) {
        unawaited(checkIfDue());
      }
    });
    // An hour-by-hour look at the clock is enough, and it costs no request.
    _hourly = Timer.periodic(const Duration(hours: 1), (Timer _) {
      if (_autoCheck) {
        unawaited(checkIfDue());
      }
    });
  }

  void stop() {
    _startupTimer?.cancel();
    _hourly?.cancel();
    _startupTimer = null;
    _hourly = null;
  }

  /// Checks only when the last check is a day old or more.
  Future<AppRelease?> checkIfDue() async {
    if (!_loaded || !_autoCheck || _checking) {
      return _available;
    }
    final DateTime? last = _lastCheckedAt;
    if (last != null && DateTime.now().difference(last) < checkEvery) {
      return _available;
    }
    return check(auto: true);
  }

  /// Asks GitHub. [auto] is true for the checks I did not ask for: then a
  /// found version opens the question, and a failure stays quiet.
  Future<AppRelease?> check({bool auto = false}) async {
    if (_checking) {
      return _available;
    }
    _checking = true;
    if (!auto) {
      _message = 'Checking for updates...';
    }
    notifyListeners();
    try {
      final AppRelease? release =
          await service.checkForUpdate(includeBeta: _beta);
      _lastCheckedAt = DateTime.now();
      try {
        await _settings.write(lastCheckKey, _lastCheckedAt!.toIso8601String());
      } on Object {
        // The date is a convenience; the check still worked.
      }
      _available = release;
      if (release == null) {
        // GitHub says "not found" both for the newest version and for a
        // repository with no release yet, so this sentence is true either way.
        _message = _beta
            ? 'No newer version was found, beta channel included. This copy '
                'is version ${service.currentVersion}.'
            : 'No newer version was found. This copy is version '
                '${service.currentVersion}.';
      } else {
        _message = null;
        _prompt = release;
      }
    } on UpdateException catch (error) {
      _message = error.message;
    } on Object catch (error) {
      _message = 'The update check failed: $error';
    }
    _checking = false;
    notifyListeners();
    return _available;
  }

  void dismissPrompt() {
    if (_prompt != null) {
      _prompt = null;
      notifyListeners();
    }
  }

  /// Downloads the file for this device, checks it, then starts the installer.
  ///
  /// On Windows the app closes after the installer starts, because the program
  /// files cannot be replaced while it runs. The installer starts the app again
  /// and my library and settings stay where they are.
  Future<bool> installNow() async {
    final AppRelease? release = _available;
    if (release == null) {
      return false;
    }
    final ReleaseFile? file = release.fileForThisDevice;
    if (file == null) {
      _message = 'This release has no file for this device.';
      notifyListeners();
      return false;
    }
    if (_downloading) {
      return false;
    }
    _downloading = true;
    _progress = 0;
    _message = 'Downloading ${file.name}...';
    notifyListeners();
    try {
      await _clearOldFiles();
      final File saved = await service.download(
        file,
        folder: _folder,
        onProgress: (int received, int total) {
          if (total <= 0) {
            return;
          }
          final double value = (received / total).clamp(0.0, 1.0).toDouble();
          if ((value - _progress).abs() >= 0.01) {
            _progress = value;
            notifyListeners();
          }
        },
      );
      _progress = 1;
      _message = 'Starting the installer...';
      notifyListeners();
      await service.startInstaller(saved);
      _downloading = false;
      if (Platform.isWindows) {
        _message = 'Fic Tracker is closing so the new version can be '
            'installed. It starts again by itself in a moment.';
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 1));
        exit(0);
      }
      _message = 'The phone opened the installer. Confirm it to finish.';
      notifyListeners();
      return true;
    } on UpdateException catch (error) {
      _message = error.message;
    } on Object catch (error) {
      _message = 'The update did not finish: $error';
    }
    _downloading = false;
    _progress = 0;
    notifyListeners();
    return false;
  }

  /// Old installers are not needed once a newer download starts.
  Future<void> _clearOldFiles() async {
    try {
      if (!_folder.existsSync()) {
        return;
      }
      await for (final FileSystemEntity entity in _folder.list()) {
        if (entity is File && entity.path.endsWith('.part')) {
          await entity.delete();
        }
      }
    } on Object {
      // Space is cleaned when the system needs it.
    }
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
