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
    // Without an AO3 sign-in an automatic sync cannot read anything. It must
    // not start a run or open the built-in browser over the shell.
    if (!await _service.isSignedIn()) {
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
    // Once a week, when the weekly full check is on, do a full check instead
    // of the short sync. A full check reads changed fics and fics that may be
    // gone.
    bool full = false;
    if (settings.weeklyFull) {
      final DateTime? lastFull = await _service.lastFullCheckAt();
      full = lastFull == null ||
          DateTime.now().difference(lastFull) >= const Duration(days: 7);
    }
    // The "Only on Wi-Fi" switch is checked inside the sync, which waits and
    // says why. A tick that finds no Wi-Fi does nothing, and the next one tries
    // again, so a phone on mobile data never sends a request.
    await _service.syncNow(full: full);
  }
}
