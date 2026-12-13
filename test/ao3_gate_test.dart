/// The AO3 queue: growing waits, a session limit and a saved block.
library;

import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late List<Ao3GateState> saved;

  RequestGate gate({int maxRequests = 200}) => RequestGate(
        minimumGap: Duration.zero,
        maxRequests: maxRequests,
        clock: () => now,
        sleep: (Duration _) async {},
        onStateChanged: saved.add,
      );

  setUp(() {
    now = DateTime(2026, 12, 13, 12);
    saved = <Ao3GateState>[];
  });

  test('each block in a row waits twice as long, up to 8 hours', () {
    final RequestGate queue = gate();

    queue.recordBlock(reason: 'first');
    expect(queue.blockLeft, const Duration(minutes: 15));

    queue.recordBlock(reason: 'second');
    expect(queue.blockLeft, const Duration(minutes: 30));

    queue.recordBlock(reason: 'third');
    expect(queue.blockLeft, const Duration(hours: 1));

    for (int i = 0; i < 10; i++) {
      queue.recordBlock(reason: 'more');
    }
    expect(queue.blockLeft, const Duration(hours: 8));
    expect(queue.strikes, 13);
  });

  test('a longer wait from AO3 wins', () {
    final RequestGate queue = gate();
    queue.recordBlock(
      reason: 'retry later',
      askedWait: const Duration(hours: 2),
    );
    expect(queue.blockLeft, const Duration(hours: 2));
  });

  test('a normal answer clears the run of blocks', () {
    final RequestGate queue = gate();
    queue.recordBlock(reason: 'first');
    queue.recordSuccess();
    expect(queue.strikes, 0);
    queue.recordBlock(reason: 'after good');
    expect(queue.blockLeft, const Duration(minutes: 15));
  });

  test('Try now ends the wait but keeps the count', () {
    final RequestGate queue = gate();
    queue.recordBlock(reason: 'first');
    queue.tryNow();
    expect(queue.isBlocked, isFalse);
    expect(queue.strikes, 1);
    queue.recordBlock(reason: 'second');
    expect(queue.blockLeft, const Duration(minutes: 30));
  });

  test('the saved state is reported and can be restored', () {
    final RequestGate queue = gate();
    queue.recordBlock(reason: 'AO3 asked for a browser check');
    expect(saved, isNotEmpty);
    expect(saved.last.reason, 'AO3 asked for a browser check');
    expect(saved.last.until, isNotNull);

    final RequestGate next = gate();
    next.restore(
      strikes: saved.last.strikes,
      until: saved.last.until,
      reason: saved.last.reason,
    );
    expect(next.isBlocked, isTrue);
    expect(next.strikes, 1);
    expect(next.blockedReason, 'AO3 asked for a browser check');
  });

  test('one session stops at its request limit', () async {
    final RequestGate queue = gate(maxRequests: 2);
    await queue.run<void>(() async {});
    await queue.run<void>(() async {});
    expect(queue.limitReached, isTrue);
    await expectLater(
      queue.run<void>(() async {}),
      throwsA(isA<Ao3SessionLimit>()),
    );
    expect(queue.requestsThisSession, 2);
  });
}
