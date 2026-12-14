/// The one queue every AO3 request goes through.
///
/// MASTER_PROMPT.md rules that live here:
/// - one request at a time across the whole app;
/// - at least 10 seconds between the start of one request and the next;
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

/// This app session has made as many AO3 requests as it may.
class Ao3SessionLimit implements Exception {
  const Ao3SessionLimit(this.limit);

  final int limit;

  @override
  String toString() => 'Ao3SessionLimit($limit)';
}

/// The gate's state, in a form that can be saved and shown.
class Ao3GateState {
  const Ao3GateState({
    required this.strikes,
    this.until,
    this.reason,
  });

  final int strikes;
  final DateTime? until;
  final String? reason;
}

/// Runs AO3 requests one after another, with a gap between them.
class RequestGate {
  RequestGate({
    this.minimumGap = kMinimumGap,
    this.maxRequests = kDefaultMaxRequests,
    Future<void> Function(Duration)? sleep,
    DateTime Function()? clock,
    this.onStateChanged,
  })  : _sleep = sleep ?? _realSleep,
        _clock = clock ?? DateTime.now;

  /// The gap between two AO3 requests. AO3 asks for at least 5 seconds, and
  /// the app waits twice that, so a big library is read slowly and safely.
  static const Duration kMinimumGap = Duration(seconds: 10);

  /// The most requests one app session may make. A new session starts again.
  static const int kDefaultMaxRequests = 200;

  /// The first wait after a block, and the longest wait.
  static const Duration kFirstBlock = Duration(minutes: 15);
  static const Duration kLongestBlock = Duration(hours: 8);

  /// The smallest gap between two request starts.
  final Duration minimumGap;

  /// Zero means no limit.
  final int maxRequests;

  /// Called when a block starts, grows, ends or is cleared, so the app can save
  /// the state and show it.
  final void Function(Ao3GateState state)? onStateChanged;

  final Future<void> Function(Duration) _sleep;
  final DateTime Function() _clock;

  /// The end of the queue. A new request waits for this.
  Future<void> _tail = Future<void>.value();

  DateTime? _lastStart;
  DateTime? _blockedUntil;
  String? _blockedReason;
  int _strikes = 0;
  int _requests = 0;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// How many blocks in a row, with no normal answer between them.
  int get strikes => _strikes;

  /// Requests started in this app session.
  int get requestsThisSession => _requests;

  /// True when this session may make no more requests.
  bool get limitReached => maxRequests > 0 && _requests >= maxRequests;

  /// When AO3 may be asked again, or null when nothing is blocked.
  DateTime? get blockedUntil => _blockedUntil;

  /// Why the app is waiting, in plain words.
  String? get blockedReason => _blockedReason;

  /// True while the app must not ask AO3.
  bool get isBlocked {
    final DateTime? until = _blockedUntil;
    return until != null && until.isAfter(_clock());
  }

  /// The rest of the wait, or zero.
  Duration get blockLeft {
    final DateTime? until = _blockedUntil;
    if (until == null) {
      return Duration.zero;
    }
    final Duration left = until.difference(_clock());
    return left.isNegative ? Duration.zero : left;
  }

  Ao3GateState get state => Ao3GateState(
        strikes: _strikes,
        until: _blockedUntil,
        reason: _blockedReason,
      );

  /// Puts back a saved state, for example after the app starts again.
  void restore({
    required int strikes,
    DateTime? until,
    String? reason,
  }) {
    _strikes = strikes < 0 ? 0 : strikes;
    _blockedUntil = until;
    _blockedReason = until == null ? null : reason;
  }

  /// Records one block. Each block in a row doubles the wait, up to 8 hours.
  /// A wait AO3 asked for wins when it is longer.
  void recordBlock({required String reason, Duration? askedWait}) {
    _strikes++;
    Duration wait = _waitForStrike(_strikes);
    if (askedWait != null && askedWait > wait) {
      wait = askedWait;
    }
    final DateTime until = _clock().add(wait);
    final DateTime? current = _blockedUntil;
    if (current == null || until.isAfter(current)) {
      _blockedUntil = until;
    }
    _blockedReason = reason;
    onStateChanged?.call(state);
  }

  /// The wait for block number [strike], starting at 15 minutes.
  static Duration _waitForStrike(int strike) {
    int minutes = kFirstBlock.inMinutes;
    for (int i = 1; i < strike; i++) {
      minutes *= 2;
      if (minutes >= kLongestBlock.inMinutes) {
        return kLongestBlock;
      }
    }
    return Duration(minutes: minutes);
  }

  /// A normal answer breaks the run of blocks.
  void recordSuccess() {
    if (_strikes == 0 && _blockedReason == null) {
      return;
    }
    _strikes = 0;
    _blockedReason = null;
    onStateChanged?.call(state);
  }

  /// "Try now": ends the wait but keeps the count, so a new block waits longer.
  void tryNow() {
    _blockedUntil = null;
    _blockedReason = null;
    onStateChanged?.call(state);
  }

  /// Stops the queue. Requests still waiting are dropped, not sent.
  void cancel() {
    _cancelled = true;
  }

  /// Lets the queue work again, for example after the session is fixed.
  void reset() {
    _cancelled = false;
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
      if (limitReached) {
        if (!result.isCompleted) {
          result.completeError(Ao3SessionLimit(maxRequests));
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
      _requests++;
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
