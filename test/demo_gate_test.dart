/// The real app gate, demo mode, and the library screen.
///
/// The point: when demo mode starts and stops, the library screen must come
/// back fresh, read from the library that is open now, not the list it showed
/// before. The gate gives each library its own widget key, which is what
/// throws the old screen away.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/demo/demo_library.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/startup.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:fic_tracker/ui/library/work_row.dart';
import 'package:fic_tracker/ui/settings/demo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late ProfileStore store;
  late Profile first;

  /// A title only my own library has.
  const String mineTitle = 'My Own Fic Only';

  /// Every title the demo library has.
  late Set<String> demoTitles;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fic_demo_gate_test_');
    store = ProfileStore(rootFolder: root.path);
    first = await store.current();
    demoTitles = <String>{
      for (final Work work
          in SampleData.generate(DemoLibrary.workCount, randomSeed: 4242))
        work.title,
    };

    // One fic in my own library, so the list is not empty.
    final AppDatabase mine = AppDatabase(filePath: store.libraryPath(first.id));
    await mine.open();
    await WorkDao.fromAppDatabase(mine).insertMany(<Work>[
      SampleData.generate(1, randomSeed: 7).first.copyWith(title: mineTitle),
    ]);
    await mine.close();
  });

  tearDown(() async {
    // Windows can keep the closed library file locked for a moment while the
    // gate finishes closing, so try the folder again for a few seconds.
    for (int i = 0; i < 100; i++) {
      try {
        if (root.existsSync()) {
          await root.delete(recursive: true);
        }
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  /// Waits for [until], pumping frames and letting real work run.
  ///
  /// Opening the demo library makes a folder, a database and 40 fics. Each
  /// database statement needs two things: real time for the file work, and a
  /// frame before the next statement starts. So every round does both, and a
  /// normal demo open needs about a thousand of them. It stops after 2000
  /// rounds or 40 seconds, and the failure names what was on screen.
  Future<void> waitFor(WidgetTester tester, Finder until) async {
    final Stopwatch clock = Stopwatch()..start();
    for (int i = 0; i < 2000; i++) {
      if (until.evaluate().isNotEmpty) {
        await settleAsync(tester, rounds: 20);
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 10));
      if (clock.elapsed > const Duration(seconds: 40)) {
        break;
      }
    }
    final List<String> texts = <String>[
      for (final Element element in find.byType(Text).evaluate().toList())
        if (element.widget case final Text text) text.data ?? '',
    ]..removeWhere((String value) => value.isEmpty);
    fail('Did not find $until after ${clock.elapsed.inSeconds}s.\n'
        'Spinners: ${find.byType(CircularProgressIndicator).evaluate().length}, '
        'demo screen: ${find.byType(DemoModeScreen).evaluate().length}, '
        'last error: ${tester.takeException()}\n'
        'On screen: $texts');
  }

  /// The titles the list shows now.
  List<String> shownTitles(WidgetTester tester) => <String>[
        for (final Element element in find.byType(WorkRow).evaluate().toList())
          if (element.widget case final WorkRow row) row.work.title,
      ];

  testWidgets('demo mode swaps the list, and leaving it gives mine back',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Waits for a widget to go away, such as the demo banner after leaving.
    Future<void> waitGone(Finder gone) async {
      final Stopwatch clock = Stopwatch()..start();
      for (int i = 0; i < 1500; i++) {
        if (gone.evaluate().isEmpty) {
          await settleAsync(tester, rounds: 20);
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 10));
        if (clock.elapsed > const Duration(seconds: 40)) {
          break;
        }
      }
      fail('Still found $gone after 40s');
    }

    // Skips the short tour and opens the Library from the side rail.
    Future<void> openLibrary(Finder ready) async {
      await settleAsync(tester, rounds: 60);
      final Finder skip = find.byKey(const ValueKey<String>('tour-skip'));
      if (skip.evaluate().isNotEmpty) {
        await tester.tap(skip);
        await settleAsync(tester, rounds: 30);
      }
      final Finder library =
          find.byKey(const ValueKey<String>('rail-page-library_all'));
      await waitFor(tester, library);
      await tester.ensureVisible(library);
      await tester.tap(library);
      await waitFor(tester, ready);
    }

    await tester.pumpWidget(ProfileGate(
      store: store,
      appVersion: '1.1.0-test',
      first: first,
    ));
    // Home is the main page now. The Library is one tap away on the rail.
    await waitFor(tester, find.byKey(const ValueKey<String>('shell-tour')));
    await openLibrary(find.text(mineTitle));
    expect(shownTitles(tester), <String>[mineTitle]);
    final State mineScreen = tester.state(find.byType(LibraryScreen));
    final Key? mineKey = tester.widget(find.byType(FicTrackerApp)).key;

    // Settings has the way in, as a new person would find it.
    final Finder settings =
        find.byKey(const ValueKey<String>('rail-page-settings'));
    await waitFor(tester, settings);
    await tester.ensureVisible(settings);
    await tester.tap(settings);
    await waitFor(tester, find.byKey(const ValueKey<String>('quick-demo')));

    await tester.tap(find.byKey(const ValueKey<String>('quick-demo')));
    await waitFor(tester, find.byKey(const ValueKey<String>('demo-switch')));

    await tester.tap(find.byKey(const ValueKey<String>('demo-switch')));
    await waitFor(tester, find.byKey(const ValueKey<String>('demo-banner')));
    await waitGone(find.text(mineTitle));
    await openLibrary(find.byType(WorkRow));

    // A fresh list: no fic of mine, and every row is a made-up fic.
    expect(find.byKey(const ValueKey<String>('demo-banner')), findsOneWidget);
    expect(find.text(mineTitle), findsNothing);
    // A new screen, built from the demo library, not the one I had.
    final State demoScreen = tester.state(find.byType(LibraryScreen));
    expect(identical(demoScreen, mineScreen), isFalse,
        reason: 'the library screen was kept instead of rebuilt');
    expect(
        tester.widget(find.byType(FicTrackerApp)).key, isNot(equals(mineKey)),
        reason: 'both libraries share one widget key, so the app is reused');

    final List<String> demoRows = shownTitles(tester);
    expect(demoRows, isNotEmpty);
    for (final String title in demoRows) {
      expect(demoTitles, contains(title),
          reason: '"$title" is not a demo fic, so the old list was kept');
    }

    // Back out of demo mode: my own list returns, and not the demo one.
    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('demo-leave')));
    await tester.tap(find.byKey(const ValueKey<String>('demo-leave')));
    await waitGone(find.byKey(const ValueKey<String>('demo-banner')));
    await openLibrary(find.text(mineTitle));

    expect(find.byKey(const ValueKey<String>('demo-banner')), findsNothing);
    expect(shownTitles(tester), <String>[mineTitle]);
    expect(identical(tester.state(find.byType(LibraryScreen)), demoScreen),
        isFalse,
        reason: 'the demo list was kept after demo mode ended');
    expect(tester.widget(find.byType(FicTrackerApp)).key, equals(mineKey),
        reason: 'my own library came back under its own key');
    for (final String title in demoRows) {
      expect(find.text(title), findsNothing,
          reason: '"$title" is a demo fic and must not stay on my list');
    }

    // Ends the gate, which closes the open library and its timer.
    await tester.pumpWidget(const SizedBox.shrink());
    await settleAsync(tester, rounds: 20);
  });
}
