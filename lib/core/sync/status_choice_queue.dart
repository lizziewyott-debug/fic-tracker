/// Keeps status-choice offers until the app can show the chooser.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// Queues status-choice offers for the start-up chooser.
///
/// It first polls for the navigator for [firstWait]. If the navigator is still
/// not ready, the fic ids stay in the queue until [navigatorReady] fires.
class StatusChoiceQueue<T> {
  StatusChoiceQueue({
    required this.isActive,
    required this.navigatorReady,
    required this.navigator,
    required this.answered,
    required this.show,
    this.firstWait = const Duration(seconds: 10),
    this.pollEvery = const Duration(milliseconds: 250),
  }) {
    navigatorReady.addListener(_wake);
  }

  /// True while the offer still belongs to the open library.
  final bool Function() isActive;

  /// Tells the queue that the navigator may be ready now.
  final Listenable navigatorReady;

  /// The navigator, or null while the app is not ready to show a screen.
  final T? Function() navigator;

  /// The fic ids I already gave a status choice.
  final Future<Set<int>> Function() answered;

  /// Opens the chooser for [workIds].
  final Future<void> Function(T navigator, List<int> workIds) show;

  /// How long to poll for the navigator before waiting for [navigatorReady].
  final Duration firstWait;

  /// How often to poll for the navigator during [firstWait].
  final Duration pollEvery;

  final Set<int> _queued = <int>{};
  final List<Completer<void>> _waiters = <Completer<void>>[];
  bool _showing = false;

  /// The fic ids that still need a chooser.
  Set<int> get pendingIds => Set<int>.unmodifiable(_queued);

  /// Adds [workIds] and opens the chooser when the navigator is ready.
  Future<void> offer(Iterable<int> workIds) async {
    if (!isActive()) {
      return;
    }
    _queued.addAll(workIds);
    if (_showing) {
      return;
    }
    _showing = true;
    try {
      while (_queued.isNotEmpty) {
        if (!isActive()) {
          _queued.clear();
          return;
        }
        final T? ready = await _waitForNavigator();
        if (ready == null || !isActive()) {
          _queued.clear();
          return;
        }
        final List<int> batch = _queued.toList(growable: false);
        _queued.clear();
        // A pause and the end of the same sync can offer overlapping fics.
        List<int> open = batch;
        try {
          final Set<int> answeredIds = await answered();
          open = batch
              .where((int id) => !answeredIds.contains(id))
              .toList(growable: false);
        } on Object {
          // Show the choice for every fic in the list.
        }
        if (open.isEmpty) {
          continue;
        }
        await show(ready, open);
      }
    } finally {
      _showing = false;
    }
  }

  Future<T?> _waitForNavigator() async {
    final int tries = pollEvery <= Duration.zero
        ? 0
        : (firstWait.inMilliseconds / pollEvery.inMilliseconds).ceil();
    for (int i = 0;; i++) {
      if (!isActive()) {
        return null;
      }
      final T? ready = navigator();
      if (ready != null) {
        return ready;
      }
      if (i >= tries) {
        break;
      }
      await Future<void>.delayed(pollEvery);
    }
    // The first wait is over. Keep the fic ids and wait for the navigator.
    while (true) {
      if (!isActive()) {
        return null;
      }
      final T? ready = navigator();
      if (ready != null) {
        return ready;
      }
      final Completer<void> waiter = Completer<void>();
      _waiters.add(waiter);
      try {
        await waiter.future;
      } finally {
        _waiters.remove(waiter);
      }
    }
  }

  /// Drops queued fic ids and wakes a wait so it can stop.
  void clear() {
    _queued.clear();
    _wake();
  }

  void dispose() {
    navigatorReady.removeListener(_wake);
    clear();
  }

  void _wake() {
    final List<Completer<void>> waiters = List<Completer<void>>.of(_waiters);
    _waiters.clear();
    for (final Completer<void> waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.complete();
      }
    }
  }
}
