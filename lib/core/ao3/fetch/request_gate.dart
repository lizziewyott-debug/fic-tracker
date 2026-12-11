/// The one queue every AO3 request goes through.
///
/// MASTER_PROMPT.md rules that live here:
/// - one request at a time across the whole app;
/// - at least 5 seconds between the start of one request and the next;
/// - obey "retry later": the gate can be told to hold every request for a while.
///
/// The waiting is done inside the gate, so a caller only has to `await`.
library;

import 'dart:async';

/// The gate was stopped, so no request was made.
class Ao3RequestCancelled implements Exception {
  const Ao3RequestCancelled();

  @override
  String toString() => 'Ao3RequestCancelled';
}

/// Runs AO3 requests one after another, with a gap between them.
class RequestGate {
  RequestGate({
    this.minimumGap = kMinimumGap,
    Future<void> Function(Duration)? sleep,
    DateTime Function()? clock,
  })  : _sleep = sleep ?? _realSleep,
        _clock = clock ?? DateTime.now;

  /// The gap if Master Prompt did not say 5 seconds.
  static const Duration kMinimumGap = Duration(seconds: 5);

  /// The smallest gap between two request starts.
  final Duration minimumGap;

  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _clock;

  /// The end of the queue. A new request waits for this.
  Future<void> _tail = Future<void>.value();

  DateTime? _lastStart;
  DateTime? _blockedUntil;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// Stops the queue. Requests still waiting are dropped, not sent.
  void cancel() {
    _cancelled = true;
  }

  /// Lets the queue work again, for example after the session is fixed.
  void reset() {
    _cancelled = false;
  }

  /// Holds every request for at least [duration], because AO3 said "retry later".
  void blockFor(Duration duration) {
    final DateTime until = _clock().add(duration);
    final DateTime? current = _blockedUntil;
    if (current == null || until.isAfter(current)) {
      _blockedUntil = until;
    }
  }

  /// How long a request made right now would have to wait.
  Duration waitNeeded() {
    final DateTime now = _clock();
    Duration wait = Duration.zero;
    final DateTime? last = _lastStart;
    if (last != null) {
      wait = last.add(minimumGap).difference(now);
    }
    final DateTime? blocked = _blockedUntil;
    if (blocked != null) {
      final Duration extra = blocked.difference(now);
      if (extra > wait) {
        wait = extra;
      }
    }
    return wait.isNegative ? Duration.zero : wait;
  }

  /// Runs [action] when it is this request's turn.
  ///
  /// Only one [action] runs at a time. The next one starts at least
  /// [minimumGap] after this one started. Throws [Ao3RequestCancelled] when the
  /// gate was cancelled before the request could start.
  Future<T> run<T>(Future<T> Function() action) {
    final Completer<T> result = Completer<T>();
    _tail = _tail.then((_) async {
      if (_cancelled) {
        if (!result.isCompleted) {
          result.completeError(const Ao3RequestCancelled());
        }
        return;
      }
      final Duration wait = waitNeeded();
      if (wait > Duration.zero) {
        await _sleep(wait);
      }
      if (_cancelled) {
        if (!result.isCompleted) {
          result.completeError(const Ao3RequestCancelled());
        }
        return;
      }
      _lastStart = _clock();
      try {
        final T value = await action();
        if (!result.isCompleted) {
          result.complete(value);
        }
      } on Object catch (error, stack) {
        if (!result.isCompleted) {
          result.completeError(error, stack);
        }
      }
    });
    // A failed request must not break the queue for the next one.
    _tail = _tail.catchError((Object _) {});
    return result.future;
  }

  static Future<void> _realSleep(Duration duration) =>
      Future<void>.delayed(duration);
}
