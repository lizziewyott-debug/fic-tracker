/// Status-choice offers stay queued when the navigator is not ready yet.
library;

import 'dart:async';

import 'package:fic_tracker/core/sync/status_choice_queue.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps an offer after the first wait and shows it when ready', () async {
    final ValueNotifier<int> ready = ValueNotifier<int>(0);
    String? navigator;
    List<int>? shown;
    final Completer<void> shownOnce = Completer<void>();
    final StatusChoiceQueue<String> queue = StatusChoiceQueue<String>(
      isActive: () => true,
      navigatorReady: ready,
      navigator: () => navigator,
      answered: () async => <int>{},
      show: (String navigator, List<int> ids) async {
        shown = ids;
        shownOnce.complete();
      },
      firstWait: const Duration(milliseconds: 80),
      pollEvery: const Duration(milliseconds: 20),
    );
    addTearDown(queue.dispose);

    final Future<void> offering = queue.offer(<int>[7]);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    expect(shown, isNull);
    expect(queue.pendingIds, <int>{7});

    // Another offer during the wait is kept too.
    await queue.offer(<int>[8]);
    expect(shown, isNull);
    expect(queue.pendingIds, <int>{7, 8});

    navigator = 'ready';
    ready.value++;
    await shownOnce.future;
    await offering;
    expect(shown, <int>[7, 8]);
    expect(queue.pendingIds, isEmpty);
  });

  test('default wait is 10 seconds', () {
    final ValueNotifier<int> ready = ValueNotifier<int>(0);
    final StatusChoiceQueue<Object> queue = StatusChoiceQueue<Object>(
      isActive: () => true,
      navigatorReady: ready,
      navigator: () => null,
      answered: () async => <int>{},
      show: (Object navigator, List<int> ids) async {},
    );
    addTearDown(queue.dispose);
    expect(queue.firstWait, const Duration(seconds: 10));
  });
}
