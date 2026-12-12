/// The Windows extras: off by default, saved and read again, the hotkey check,
/// and a service that does nothing on a machine that is not Windows.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/windows/windows_extras.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/windows_extras_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// A host that writes down every call, so a test can see what would happen.
class _RecordingHost implements WindowsHost {
  final List<String> calls = <String>[];

  @override
  Future<void> setPreventClose({required bool on}) async {
    calls.add('preventClose:$on');
  }

  @override
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  }) async {
    calls.add('tray:$on');
  }

  @override
  Future<void> setStartWithWindows({required bool on}) async {
    calls.add('startWithWindows:$on');
  }

  @override
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  }) async {
    calls.add('hotkey:${combination?.label ?? 'none'}');
  }
}

/// A host that fails, to check that a failure becomes one sentence.
class _BrokenHost implements WindowsHost {
  @override
  Future<void> setPreventClose({required bool on}) async =>
      throw StateError('no');

  @override
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  }) async =>
      throw StateError('no');

  @override
  Future<void> setStartWithWindows({required bool on}) async =>
      throw StateError('no');

  @override
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  }) async =>
      throw StateError('no');
}

void main() {
  late TestLibrary library;

  setUp(() async {
    library = await TestLibrary.open();
  });

  tearDown(() async {
    WindowsExtras.shared = null;
    await library.dispose();
  });

  test('every extra is off until I turn it on', () async {
    final _RecordingHost host = _RecordingHost();
    final WindowsExtras extras =
        WindowsExtras(settings: library.settings, host: host);
    await extras.load();

    expect(extras.values.tray, isFalse);
    expect(extras.values.startWithWindows, isFalse);
    expect(extras.values.hotkey, isFalse);
    expect(extras.values.anyOn, isFalse);
    expect(extras.values.combination, WindowsExtraSettings.defaultCombination);
    expect(extras.quickAddHotKey, isNull);
  });

  test('the switches and the hotkey are saved and read again', () async {
    final WindowsExtras first = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await first.load();
    await first.save(const WindowsExtraSettings(
      tray: true,
      startWithWindows: true,
      hotkey: true,
      combination: 'Ctrl+Shift+K',
    ));

    final WindowsExtras second = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await second.load();

    expect(second.values.tray, isTrue);
    expect(second.values.startWithWindows, isTrue);
    expect(second.values.hotkey, isTrue);
    expect(second.values.combination, 'Ctrl+Shift+K');
    expect(second.quickAddHotKey?.label, 'Ctrl+Shift+K');
    expect(second.values.anyOn, isTrue);
  });

  test('a broken saved setting reads as everything off', () async {
    await library.settings.write(WindowsExtras.key, 'not json at all');

    final WindowsExtras extras = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await extras.load();

    expect(extras.values.anyOn, isFalse);
    expect(extras.values.combination, WindowsExtraSettings.defaultCombination);
  });

  test('a saved hotkey with wrong words reads as the default hotkey', () async {
    await library.settings.write(
      WindowsExtras.key,
      '{"tray":true,"hotkey":true,"combination":"Ctrl+Alt+Q+W"}',
    );

    final WindowsExtras extras = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await extras.load();

    expect(extras.values.tray, isTrue);
    expect(extras.values.combination, WindowsExtraSettings.defaultCombination);
  });

  group('the hotkey check', () {
    test('reads words in any order and any spelling as one hotkey', () {
      expect(checkHotkey('ctrl+alt+f').combination?.label, 'Ctrl+Alt+F');
      expect(checkHotkey('ALT + CTRL + f').combination?.label, 'Ctrl+Alt+F');
      expect(
        checkHotkey('shift+alt+ctrl+k').combination?.label,
        'Ctrl+Alt+Shift+K',
      );
      expect(checkHotkey('Win+F2').combination?.label, 'Win+F2');
      expect(checkHotkey('control+option+1').combination?.label, 'Ctrl+Alt+1');
    });

    test('refuses words that are not a hotkey, with a plain reason', () {
      for (final String bad in <String>[
        '',
        'F',
        'Ctrl',
        'Ctrl+Alt',
        'Ctrl+Alt+Q+W',
        'Ctrl+Alt+Home',
        'Ctrl+Alt+F13',
        'Ctrl+Ctrl+F',
        'Shift+F',
      ]) {
        final HotkeyCheck check = checkHotkey(bad);
        expect(check.isOk, isFalse, reason: bad);
        expect(check.problem, isNotNull, reason: bad);
        expect(check.problem!.length, greaterThan(10), reason: bad);
      }
    });

    test('Shift alone is not enough, and says why', () {
      final HotkeyCheck check = checkHotkey('Shift+K');
      expect(check.isOk, isFalse);
      expect(check.problem, contains('Ctrl, Alt or Win'));
    });
  });

  test('turning the hotkey on with wrong words keeps it off and says why',
      () async {
    final WindowsExtras extras = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await extras.load();

    final String? problem =
        await extras.setHotkey(on: true, combination: 'Ctrl+Alt');

    expect(problem, isNotNull);
    expect(extras.values.hotkey, isFalse);
    expect(extras.quickAddHotKey, isNull);

    final String? ok = await extras.setHotkey(on: true, combination: 'ctrl+f');
    expect(ok, isNull);
    expect(extras.values.hotkey, isTrue);
    expect(extras.values.combination, 'Ctrl+F');
  });

  group('on a machine that is not Windows', () {
    test('nothing is called and nothing is thrown', () async {
      final _RecordingHost host = _RecordingHost();
      final WindowsExtras extras =
          WindowsExtras(settings: library.settings, host: host);
      await extras.load();

      await extras.save(const WindowsExtraSettings(
        tray: true,
        startWithWindows: true,
        hotkey: true,
      ));

      expect(host.calls, isEmpty);
      expect(extras.problem, isNull);
      expect(extras.values.anyOn, isTrue,
          reason: 'the switches are still saved for the next Windows start');
    });

    test('a failing host is not reached, so no problem is shown', () async {
      final WindowsExtras extras =
          WindowsExtras(settings: library.settings, host: _BrokenHost());
      await extras.load();

      await extras.apply();

      expect(extras.problem, isNull);
    });
    // On a Windows machine these two tests describe the wrong machine, so they
    // are skipped there instead of failing the release build.
  }, skip: Platform.isWindows ? 'This machine is Windows.' : false);

  group('the screen', () {
    Widget app(ThemeController themes) {
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
      final ValueNotifier<int> revision = ValueNotifier<int>(0);
      addTearDown(revision.dispose);
      return AppScope(
        database: library.database,
        workDao: library.workDao,
        settingsDao: library.settings,
        backupService: BackupService(
          database: library.database,
          settings: library.settings,
          defaultFolder: Directory(p.join(library.directory.path, 'backups')),
        ),
        themes: themes,
        rootFolder: library.directory.path,
        appVersion: '1.1.0-test',
        libraryRevision: revision,
        downloads: parts.downloads,
        downloadQueue: parts.downloadQueue,
        downloadStore: parts.downloadStore,
        readerStore: parts.readerStore,
        child: MaterialApp(
          theme: buildAppTheme(themes.lightPalette),
          home: const WindowsExtrasScreen(),
        ),
      );
    }

    Future<void> pumpWork(WidgetTester tester, {int rounds = 30}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    testWidgets('three switches, all off, and a switch is saved',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ThemeController themes = ThemeController(library.settings);
      await tester.runAsync(themes.load);

      await tester.pumpWidget(app(themes));
      await pumpWork(tester);

      for (final String key in <String>[
        'windows-tray',
        'windows-start',
        'windows-hotkey',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
        expect(
          tester
              .widget<SwitchListTile>(find.byKey(ValueKey<String>(key)))
              .value,
          isFalse,
          reason: key,
        );
      }

      await tester.tap(find.byKey(const ValueKey<String>('windows-tray')));
      await pumpWork(tester);

      expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const ValueKey<String>('windows-tray')))
            .value,
        isTrue,
      );
      final String? saved = await tester.runAsync<String?>(
        () => library.settings.read(WindowsExtras.key),
      );
      expect(saved, contains('"tray":true'));
    });

    testWidgets('wrong hotkey words show the reason and stay off',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ThemeController themes = ThemeController(library.settings);
      await tester.runAsync(themes.load);

      await tester.pumpWidget(app(themes));
      await pumpWork(tester);

      await tester.enterText(
        find.byKey(const ValueKey<String>('windows-hotkey-field')),
        'Ctrl+Alt',
      );
      await tester
          .tap(find.byKey(const ValueKey<String>('windows-hotkey-save')));
      await pumpWork(tester);

      expect(find.textContaining('Add the key to press'), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const ValueKey<String>('windows-hotkey')))
            .value,
        isFalse,
      );
    });
  });

  test('the hotkey callback is only remembered, not called, by saving',
      () async {
    final WindowsExtras extras = WindowsExtras(
        settings: library.settings, host: const NoopWindowsHost());
    await extras.load();
    bool pressed = false;
    extras.onQuickAdd = () => pressed = true;

    await extras.save(const WindowsExtraSettings(hotkey: true));

    expect(pressed, isFalse);
    expect(extras.quickAddHotKey, isNotNull);
  });
}
