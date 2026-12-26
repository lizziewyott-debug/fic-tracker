/// Home opens with saved data, keeps layout choices per profile, and folds
/// widgets on a phone screen.
library;

import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder');
}

Future<void> _waitGone(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder to go');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
    final List<Work> works = SampleData.generate(40, randomSeed: 9);
    await library.workDao.insertMany(works);
  });

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  Future<void> pumpHome(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: const Scaffold(body: HomeScreen()),
    ));
    await settleAsync(tester, rounds: 80);
    await tester.pump();
  }

  testWidgets('Home shows widgets, hides and resets them, and saves choices',
      (WidgetTester tester) async {
    await pumpHome(tester, const Size(1400, 900));

    expect(
        find.byKey(const ValueKey<String>('home-customize')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('home-widget-continue_reading')),
        findsOneWidget);
    expect(find.text('Continue reading'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final HomeLayoutStore store = HomeLayoutStore(library.settings);
    Future<HomeLayout> loadLayout() async =>
        (await tester.runAsync(store.loadLayout))!;
    Future<HomePreferences> loadPrefs() async =>
        (await tester.runAsync(store.loadPreferences))!;
    expect((await loadLayout()).visibleIds, HomeWidgetId.values);

    // Hide the first widget and turn on compact and e-ink mode.
    await tester.tap(find.byKey(const ValueKey<String>('home-customize')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(
        const ValueKey<String>('home-customize-visible-continue_reading')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('home-pref-compact')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('home-pref-eink')));
    await tester.pump();
    await tester
        .tap(find.byKey(const ValueKey<String>('home-pref-hide-titles')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('home-customize-done')));
    await _waitGone(tester,
        find.byKey(const ValueKey<String>('home-widget-continue_reading')));
    await settleAsync(tester, rounds: 20);

    final HomeLayout saved = await loadLayout();
    expect(saved.visibleIds.contains(HomeWidgetId.continueReading), isFalse);
    final HomePreferences prefs = await loadPrefs();
    expect(prefs.compact, isTrue);
    expect(prefs.eInk, isTrue);
    expect(prefs.hideTitles, isTrue);
    expect(find.byKey(const ValueKey<String>('home-widget-continue_reading')),
        findsNothing);

    // Reset to default puts every widget back and keeps layout usable.
    await tester.tap(find.byKey(const ValueKey<String>('home-customize')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(const ValueKey<String>('home-reset-layout')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('home-customize-done')));
    await _waitFor(tester,
        find.byKey(const ValueKey<String>('home-widget-continue_reading')));
    await settleAsync(tester, rounds: 20);
    expect((await loadLayout()).visibleIds, HomeWidgetId.values);
    expect(find.byKey(const ValueKey<String>('home-widget-continue_reading')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone each widget folds and opens without overflow',
      (WidgetTester tester) async {
    await pumpHome(tester, const Size(400, 800));
    expect(tester.takeException(), isNull);
    final Finder fold =
        find.byKey(const ValueKey<String>('home-collapse-continue_reading'));
    expect(fold, findsOneWidget);
    await tester.tap(fold);
    await tester.pump();
    expect(find.byIcon(Icons.expand_more), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
