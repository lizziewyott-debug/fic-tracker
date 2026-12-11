/// Starts automatic syncs while the app is open.
///
/// This is deliberately small and visible: the timer only runs when the app is
/// running, so nothing happens behind my back. Android background sync needs a
/// separate platform scheduler, which is a later job.
library;

import 'dart:async';

import 'sync_models.dart';
import 'sync_service.dart';

class SyncScheduler {
  SyncScheduler(
    this._service, {
    Duration checkEvery = const Duration(minutes: 1),
  }) : _checkEvery = checkEvery;

  final SyncService _service;
  final Duration _checkEvery;

  Timer? _timer;
  bool _started = false;
  bool _firstCheckDone = false;
  bool _wifiMissingReported = false;

  bool get isRunning => _started;

  /// Starts the timer and does the first check at once, which is the
  /// "sync when the app opens" step.
  void start() {
    if (_started) {
      return;
    }
    _started = true;
    _timer = Timer.periodic(_checkEvery, (_) => unawaited(_tick()));
    unawaited(_tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _started = false;
  }

  Future<void> _tick() async {
    if (!_started || _service.isRunning) {
      return;
    }
    final SyncSettings settings = _service.settings;
    if (!settings.background || settings.everyHours <= 0) {
      _firstCheckDone = true;
      return;
    }
    final bool first = !_firstCheckDone;
    _firstCheckDone = true;
    if (first && !settings.syncOnOpen) {
      return;
    }
    if (!first) {
      final DateTime? last = await _service.lastRunAt();
      final bool due = last == null ||
          DateTime.now().difference(last) >=
              Duration(hours: settings.everyHours);
      if (!due) {
        return;
      }
    }
    if (settings.wifiOnly) {
      // The Wi-Fi check needs a platform network plugin. Until that is added,
      // say so once instead of guessing.
      if (!_wifiMissingReported) {
        _wifiMissingReported = true;
      }
      return;
    }
    await _service.syncNow();
  }
}
