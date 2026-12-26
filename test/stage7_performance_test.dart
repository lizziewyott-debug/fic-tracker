/// Stage 7: start-up and memory check with 10,000 made-up fics in a temporary
/// library.
library;

import 'dart:io';

import 'package:fic_tracker/core/performance/performance_check.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/performance_check_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 600}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting for $finder');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('10,000 made-up fics open quickly and leave no temporary copy',
      timeout: const Timeout(Duration(minutes: 3)), () async {
    final Set<String> before = Directory.systemTemp
        .listSync()
        .whereType<Directory>()
        .map((Directory d) => d.path)
        .where((String path) => path.contains('fic_perf_'))
        .toSet();

    final PerformanceResult result = await runPerformanceCheck(ficCount: 10000);

    expect(result.ficCount, 10000);
    expect(result.openMs, greaterThanOrEqualTo(0));
    expect(result.firstPageMs, greaterThanOrEqualTo(0));
    expect(result.countMs, greaterThanOrEqualTo(0));
    expect(result.allMs, greaterThanOrEqualTo(0));
    expect(result.rssBeforeBytes, greaterThan(0));
    expect(result.rssAfterBytes, greaterThan(0));
    expect(result.tempDeleted, isTrue);
    expect(result.startupFast, isTrue,
        reason: 'open ${result.openMs} ms, page ${result.firstPageMs} ms');
    expect(result.memoryStable, isTrue,
        reason: 'memory change ${result.rssDeltaBytes} bytes');
    // ignore: avoid_print
    print(
        'PERF 10000: open=${result.openMs}ms firstPage=${result.firstPageMs}ms '
        'count=${result.countMs}ms all=${result.allMs}ms '
        'rssDelta=${result.rssDeltaBytes} bytes');

    final Set<String> after = Directory.systemTemp
        .listSync()
        .whereType<Directory>()
        .map((Directory d) => d.path)
        .where((String path) => path.contains('fic_perf_'))
        .toSet();
    expect(after.difference(before), isEmpty,
        reason: 'the temporary library is deleted after the check');
  });

  testWidgets('the check screen runs with a small sample and shows results',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
    });
    addTearDown(library.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      home: PerformanceCheckScreen(
        ficCount: 300,
        runCheck: (int count) async => const PerformanceResult(
          ficCount: 300,
          openMs: 12,
          firstPageMs: 21,
          countMs: 4,
          allMs: 120,
          rssBeforeBytes: 1000000,
          rssAfterBytes: 2000000,
          tempDeleted: true,
        ),
      ),
    ));
    await settleAsync(tester);

    expect(
        find.byKey(const ValueKey<String>('performance-run')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('performance-run')));
    await settleAsync(tester, rounds: 20);
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('performance-summary')));

    expect(
        find.byKey(const ValueKey<String>('performance-open')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('performance-page')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('performance-count')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('performance-all')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('performance-memory')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('performance-temp')), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
  });
}
