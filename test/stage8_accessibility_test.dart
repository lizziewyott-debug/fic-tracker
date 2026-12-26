/// Stage 8 accessibility checks: contrast pairs for every theme, large-text
/// layout on Home, the shell side rail and dialog text, and screen reader
/// labels and actions for the main controls.
library;

import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:fic_tracker/core/shell/shell_state.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/home/home_screen.dart';
import 'package:fic_tracker/ui/shell/app_shell.dart';
import 'package:fic_tracker/ui/shell/sync_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 600}) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all 30 themes keep text, buttons, cards and status colours readable',
      () {
    for (final AppPalette palette in AppPalette.all) {
      final ThemeData theme = buildAppTheme(palette);
      final ColorScheme c = theme.colorScheme;
      void readable(Color text, Color fill, String where) {
        final double ratio = contrastRatio(text, fill);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '${palette.name} / $where is only '
              '${ratio.toStringAsFixed(2)}:1, needs 4.5:1',
        );
      }

      readable(c.onPrimary, c.primary, 'button text');
      readable(c.onPrimaryContainer, c.primaryContainer, 'selected rail text');
      readable(c.onSecondary, c.secondary, 'accent text');
      readable(c.onSecondaryContainer, c.secondaryContainer, 'pill text');
      readable(c.onError, c.error, 'error button text');
      readable(c.onSurface, c.surface, 'card text');
      readable(c.onSurfaceVariant, c.surface, 'muted card text');
      readable(c.onSurfaceVariant, c.surfaceContainerHighest,
          'muted text on a chip or table header');
      readable(c.onSurface, c.surfaceContainerHighest, 'text on a chip');
      readable(c.error, c.surface, 'error message on a card');
      readable(c.error, c.background, 'error message on the page');
      readable(c.onInverseSurface, c.inverseSurface, 'inverse text');
    }
  });

  testWidgets('Home and its cards do not overflow with large text',
      (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      final HomeLayoutStore layout = HomeLayoutStore(library.settings);
      await layout.saveLayout(await layout.loadLayout());
    });

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: const MediaQuery(
        data: MediaQueryData(
          size: Size(400, 800),
          textScaler: TextScaler.linear(2.0),
        ),
        child: Scaffold(body: HomeScreen()),
      ),
    ));
    await _waitFor(tester,
        find.byKey(const ValueKey<String>('home-widget-continue_reading')));
    await settleAsync(tester, rounds: 60);

    expect(
        find.byKey(const ValueKey<String>('home-customize')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the side rail and Sync button work at large text with labels',
      (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() => ShellStateStore(library.settings)
        .save(ShellState().copyWith(tourDone: true)));

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: const MediaQuery(
        data: MediaQueryData(
          size: Size(1200, 900),
          textScaler: TextScaler.linear(2.0),
        ),
        child: Scaffold(body: AppShell()),
      ),
    ));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('rail-section-home')));
    await settleAsync(tester, rounds: 80);

    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final SemanticsNode homeNode = tester.getSemantics(
          find.byKey(const ValueKey<String>('rail-section-home')));
      expect(homeNode.label, contains('Home'));
      expect(
          homeNode.getSemanticsData().hasFlag(SemanticsFlag.isSelected), isTrue,
          reason: 'the current Home rail item is announced as selected');
      expect(
        homeNode.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: 'a screen reader can activate a rail destination',
      );
      final SemanticsNode settingsNode = tester.getSemantics(
          find.byKey(const ValueKey<String>('rail-page-settings')));
      expect(settingsNode.label, contains('Settings'));
      expect(
        settingsNode.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      final SemanticsNode collapse = tester
          .getSemantics(find.byKey(const ValueKey<String>('rail-toggle')));
      expect(collapse.label, contains('Collapse the side rail'));
    } finally {
      handle.dispose();
    }
    expect(
        find.byKey(const ValueKey<String>('sync-button-main')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Sync button has a screen reader name, hint and tap action',
      (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: const Scaffold(body: SyncButton()),
    ));
    await settleAsync(tester, rounds: 30);
    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final SemanticsNode node = tester
          .getSemantics(find.byKey(const ValueKey<String>('sync-button-main')));
      expect(node.label, 'Sync is off in this build');
      expect(node.hint, 'Sync is off in this build');
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
    } finally {
      handle.dispose();
    }
    expect(tester.takeException(), isNull);
  });
}
