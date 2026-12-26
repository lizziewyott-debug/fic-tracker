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
import '../i18n/strings.dart';
import 'rollback.dart';
import 'update_service.dart';

class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.service,
    required SettingsDao settings,
    required Directory folder,
    this.backupBeforeUpdate,
    this.exitForInstall,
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

  /// Makes a backup before an installer starts and returns its path. Null in
  /// small tests that do not need a backup.
  final Future<String?> Function()? backupBeforeUpdate;

  /// Closes the app after a Windows installer starts. Null exits the process;
  /// tests pass an empty function so the test runner keeps running.
  final void Function()? exitForInstall;

  bool _autoCheck = true;
  bool _beta = false;
  bool _loaded = false;
  bool _checking = false;
  bool _downloading = false;
  double _progress = 0;
  String? _message;
  bool _failed = false;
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

  /// True when [message] explains a problem rather than a normal status.
  bool get failed => _failed;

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
    _failed = false;
    if (!auto) {
      _message = tr('updates.checking');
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
            ? tr('updates.no_newer_beta',
                <String, String>{'value1': service.currentVersion})
            : tr('updates.no_newer',
                <String, String>{'value1': service.currentVersion});
      } else {
        _message = null;
        _prompt = release;
      }
    } on UpdateException catch (error) {
      _message = error.message;
      _failed = true;
    } on Object catch (error) {
      _message = plainReason(error, action: tr('error.action.check_updates'));
      _failed = true;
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
      _message = tr('error.update.no_file_device');
      _failed = true;
      notifyListeners();
      return false;
    }
    if (_downloading) {
      return false;
    }
    _downloading = true;
    _failed = false;
    _progress = 0;
    _message = tr('updates.downloading', <String, String>{'value1': file.name});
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
      if (backupBeforeUpdate != null) {
        _message = tr('updates.making_backup');
        notifyListeners();
        try {
          final String? backupPath = await backupBeforeUpdate!();
          if (backupPath == null || backupPath.isEmpty) {
            throw StateError('no backup');
          }
          await RollbackStore(_settings).saveLastInstall(InstallRecord(
            fromVersion: service.currentVersion,
            toVersion: release.version,
            backupPath: backupPath,
            at: DateTime.now(),
          ));
        } on Object catch (error) {
          _failed = true;
          _message = plainReason(error,
              action: tr('error.action.backup_before_update'));
          _downloading = false;
          _progress = 0;
          notifyListeners();
          return false;
        }
      }
      _message = tr('updates.starting_installer');
      notifyListeners();
      await service.startInstaller(saved);
      _downloading = false;
      if (Platform.isWindows) {
        _message = tr('updates.closing_for_install');
        notifyListeners();
        await Future<void>.delayed(const Duration(seconds: 1));
        (exitForInstall ?? () => exit(0))();
      }
      _message = tr('updates.phone_opened_installer');
      notifyListeners();
      return true;
    } on UpdateException catch (error) {
      _message = error.message;
      _failed = true;
    } on Object catch (error) {
      _message = plainReason(error, action: tr('error.action.install_update'));
      _failed = true;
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
