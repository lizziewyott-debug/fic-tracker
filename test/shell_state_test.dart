/// Side rail state, pins, recent pages, shortcuts and the saved copy.
library;

import 'package:fic_tracker/core/shell/shell_state.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults are open, wide enough and keep all sections', () {
    final ShellState state = ShellState();
    expect(state.railExpanded, isTrue);
    expect(state.railWidth, 248);
    expect(state.collapsedSections, isEmpty);
    expect(state.hiddenSections, isEmpty);
    expect(state.tourDone, isFalse);
    expect(state.isHidden(ShellSection.home), isFalse);
    for (final ShellPageId page in ShellPageId.values) {
      expect(page.key, isNotEmpty);
      expect(page.labelKey, startsWith('shell.page.'));
      expect(page.titleKey, endsWith('.title'));
    }
    expect(ShellPageId.values.length, 31);
    expect(kPhoneMainPages.length, 4);
    expect(kPhoneMainPages.first, ShellPageId.home);
  });

  test('rail can fold and its width stays in a usable range', () {
    ShellState state = ShellState();
    state = state.withRail(expanded: false);
    expect(state.railExpanded, isFalse);
    expect(state.withRail(width: 10).railWidth, 190);
    expect(state.withRail(width: 9000).railWidth, 420);
    expect(state.withRail(width: 300).railWidth, 300);
  });

  test('sections fold, hide and take a display name', () {
    ShellState state = ShellState();
    state = state.withSectionCollapsed(ShellSection.tools, true);
    expect(state.collapsedSections.contains(ShellSection.tools), isTrue);
    expect(
        state.withSectionCollapsed(ShellSection.tools, false).collapsedSections,
        isEmpty);

    state = state.withSectionHidden(ShellSection.browse, true);
    expect(state.isHidden(ShellSection.browse), isTrue);
    expect(
        state
            .withSectionHidden(ShellSection.home, true)
            .isHidden(ShellSection.home),
        isFalse);
    expect(
        state
            .withSectionHidden(ShellSection.account, true)
            .isHidden(ShellSection.account),
        isFalse);
    expect(state.withSectionHidden(ShellSection.browse, false).hiddenSections,
        isEmpty);

    state = state.withSectionName(ShellSection.library, '  My stacks  ');
    expect(state.sectionNames[ShellSection.library], 'My stacks');
    expect(state.withSectionName(ShellSection.library, '   ').sectionNames,
        isEmpty);
    expect(ShellState().sectionLabel(ShellSection.library),
        ShellSection.library.labelKey);
  });

  test('pins keep order, can move and have a limit', () {
    ShellState state =
        ShellState().pin('home').pin('shelf:3').pin('library_all');
    expect(state.pinned, <String>['home', 'shelf:3', 'library_all']);
    expect(state.pin('home').pinned, state.pinned);
    state = state.reorderPinned(0, 3);
    expect(state.pinned, <String>['shelf:3', 'library_all', 'home']);
    state = state.unpin('shelf:3');
    expect(state.pinned, <String>['library_all', 'home']);
    expect(state.reorderPinned(99, 0).pinned, state.pinned);
    final List<String> many = <String>[
      for (int i = 0; i < 40; i++) 'page-$i',
    ];
    expect(state.withPinned(many).pinned.length, 24);
  });

  test('recent pages are newest first, unique and limited', () {
    ShellState state = ShellState();
    for (int i = 0; i < 12; i++) {
      state = state.visited('page-$i');
    }
    expect(state.recent.first, 'page-11');
    expect(state.recent.length, ShellState.recentLimit);
    state = state.visited('page-5');
    expect(state.recent.first, 'page-5');
    expect(state.recent.where((String p) => p == 'page-5').length, 1);
  });

  test('shortcuts can change, give a key away and reset', () {
    ShellState state = ShellState();
    expect(state.shortcutFor(ShellShortcutAction.sync), 'ctrl+shift+s');
    expect(state.shortcutFor(ShellShortcutAction.home), 'ctrl+1');

    state = state.assignShortcut(ShellShortcutAction.sync, 'ctrl+7');
    expect(state.shortcutFor(ShellShortcutAction.sync), 'ctrl+7');

    // Giving a key to another action takes it from the first one.
    state = state.assignShortcut(ShellShortcutAction.search, 'ctrl+7');
    expect(state.shortcutFor(ShellShortcutAction.search), 'ctrl+7');
    expect(state.shortcutFor(ShellShortcutAction.sync), 'unset');

    state = state.withShortcut(ShellShortcutAction.home, 'none');
    expect(state.shortcutFor(ShellShortcutAction.home), 'none');

    state = state.resetShortcuts();
    expect(state.shortcutFor(ShellShortcutAction.home), 'ctrl+1');
    expect(state.shortcutFor(ShellShortcutAction.search), 'ctrl+f');
    expect(state.shortcutFor(ShellShortcutAction.sync), 'ctrl+shift+s');
    expect(shortcutLabel('ctrl+shift+s'), 'Ctrl+Shift+S');
    expect(shortcutLabel('none'), '');
    expect(shortcutLabel('alt+1'), 'Alt+1');
    expect(
        ShellShortcutAction.byKey('keys'), ShellShortcutAction.shortcutsHelp);
    expect(ShellShortcutAction.byKey('missing'), isNull);
  });

  test('state saves and reads back, including tour and sections', () async {
    final ShellTestHost host = ShellTestHost();
    await host.open();
    addTearDown(host.dispose);

    ShellState state = ShellState()
        .withRail(expanded: false, width: 310)
        .withSectionCollapsed(ShellSection.track, true)
        .withSectionHidden(ShellSection.browse, true)
        .withSectionName(ShellSection.tools, 'My tools')
        .pin('home')
        .pin('shelf:2')
        .visited('goals')
        .assignShortcut(ShellShortcutAction.commandPalette, 'ctrl+k');
    state = state.copyWith(tourDone: true);
    // Some pages use the default palette key already; re-apply the default so
    // the round trip keeps a real token.
    state = state.withShortcut(ShellShortcutAction.commandPalette, 'ctrl+k');

    await host.store.save(state);
    final ShellState back = await host.store.load();
    expect(back.railExpanded, isFalse);
    expect(back.railWidth, 310);
    expect(back.collapsedSections, contains(ShellSection.track));
    expect(back.hiddenSections, contains(ShellSection.browse));
    expect(back.sectionNames[ShellSection.tools], 'My tools');
    expect(back.pinned, <String>['home', 'shelf:2']);
    expect(back.recent, <String>['goals']);
    expect(back.shortcutFor(ShellShortcutAction.commandPalette), 'ctrl+k');
    expect(back.tourDone, isTrue);
  });

  test('damaged or missing state gives safe defaults', () async {
    final ShellTestHost host = ShellTestHost();
    await host.open();
    addTearDown(host.dispose);

    expect((await host.store.load()).railExpanded, isTrue);
    await host.lib.settings.write(ShellStateStore.key, '{bad json');
    expect((await host.store.load()).pinned, isEmpty);
    await host.lib.settings.write(
        ShellStateStore.key,
        '{"railWidth":5,"pinned":["ok","",3],"recent":["a"],'
        '"shortcuts":{"home":"bogus","sync":"ctrl+7"},'
        '"sectionNames":{"tools":" "},"hiddenSections":["home"]}');
    final ShellState state = await host.store.load();
    expect(state.railWidth, 190);
    expect(state.pinned, <String>['ok']);
    expect(state.recent, <String>['a']);
    expect(state.shortcutFor(ShellShortcutAction.home), 'ctrl+1');
    expect(state.shortcutFor(ShellShortcutAction.sync), 'ctrl+7');
    expect(state.sectionNames, isEmpty);
    expect(state.isHidden(ShellSection.home), isFalse);
  });
}

class ShellTestHost {
  late TestLibrary lib;
  late ShellStateStore store;

  Future<void> open() async {
    lib = await TestLibrary.open();
    store = ShellStateStore(lib.settings);
  }

  Future<void> dispose() => lib.dispose();
}
