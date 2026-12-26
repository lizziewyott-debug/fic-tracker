/// Stage 8 portable Windows copy: marker detection, data folder beside the app,
/// no start-with-Windows registry change, the visible portable notice, and the
/// release files and docs that make the zip.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/profiles/portable_mode.dart';
import 'package:fic_tracker/core/windows/windows_extras.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/about_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

class _RecordingHost implements WindowsHost {
  final List<String> calls = <String>[];

  @override
  Future<void> setPreventClose({required bool on}) async {
    calls.add('preventClose');
  }

  @override
  Future<void> setTray({
    required bool on,
    VoidCallback? onShow,
    VoidCallback? onQuit,
  }) async {
    calls.add('tray');
  }

  @override
  Future<void> setStartWithWindows({required bool on}) async {
    calls.add('startWithWindows');
  }

  @override
  Future<void> setHotkey({
    required HotkeyCombination? combination,
    VoidCallback? onPressed,
  }) async {
    calls.add('hotkey');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('portable data folder', () {
    test('a portable marker next to the exe keeps data beside the app', () {
      final Directory temp =
          Directory.systemTemp.createTempSync('fic-portable-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final String exe = p.join(temp.path, 'fic_tracker.exe');
      File(exe).writeAsStringSync('made-up exe placeholder');
      final String support = p.join(temp.path, 'appdata');
      Directory(support).createSync();

      final AppDataRoot normal = resolveAppDataRoot(
        executablePath: exe,
        supportPath: support,
        isWindows: true,
      );
      expect(normal.portable, isFalse);
      expect(normal.path, support);

      File(p.join(temp.path, kPortableMarkerName))
          .writeAsStringSync('portable');
      final AppDataRoot portable = resolveAppDataRoot(
        executablePath: exe,
        supportPath: support,
        isWindows: true,
      );
      expect(portable.portable, isTrue);
      expect(portable.path, p.join(temp.path, kPortableDataFolderName));
      expect(Directory(portable.path).existsSync(), isFalse,
          reason: 'the resolver only chooses the path');
    });

    test('the marker does nothing outside Windows or in a parent folder', () {
      final Directory temp =
          Directory.systemTemp.createTempSync('fic-portable-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final Directory app = Directory(p.join(temp.path, 'app'))..createSync();
      final String exe = p.join(app.path, 'fic_tracker.exe');
      File(exe).writeAsStringSync('placeholder');
      File(p.join(temp.path, kPortableMarkerName))
          .writeAsStringSync('portable');
      final String support = p.join(temp.path, 'appdata');

      expect(
        resolveAppDataRoot(
          executablePath: exe,
          supportPath: support,
          isWindows: true,
        ).portable,
        isFalse,
        reason: 'the marker must sit next to the exe',
      );
      File(p.join(app.path, kPortableMarkerName)).writeAsStringSync('portable');
      expect(
        resolveAppDataRoot(
          executablePath: exe,
          supportPath: support,
          isWindows: false,
        ).portable,
        isFalse,
        reason: 'only the Windows copy is portable',
      );
    });
  });

  test('a portable copy never turns start with Windows on', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final _RecordingHost host = _RecordingHost();
    await library.settings.write(
      WindowsExtras.key,
      '{"tray":true,"startWithWindows":true,"hotkey":false}',
    );

    final WindowsExtras extras = WindowsExtras(
      settings: library.settings,
      host: host,
      portable: true,
    );
    await extras.load();
    expect(extras.portable, isTrue);
    expect(extras.canStartWithWindows, isFalse);
    expect(extras.values.startWithWindows, isFalse);
    expect(extras.values.tray, isTrue);

    await extras.setStartWithWindows(on: true);
    expect(extras.values.startWithWindows, isFalse);
    expect(host.calls, isNot(contains('startWithWindows')));
  });

  testWidgets('About says where a portable copy keeps data', (tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    final String root = p.join(library.directory.path, kPortableDataFolderName);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: root,
      appVersion: '1.5.0-test',
      portable: true,
      home: const AboutScreen(),
    ));
    await tester.pump();

    expect(
        find.byKey(const ValueKey<String>('about-portable')), findsOneWidget);
    expect(find.textContaining('Portable copy'), findsWidgets);
    expect(find.textContaining(kPortableDataFolderName), findsWidgets);
    expect(find.textContaining(root), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a portable copy shows the banner above its screens',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Column(
      children: <Widget>[PortableBanner(), Expanded(child: SizedBox())],
    ))));
    await tester.pump();

    expect(
        find.byKey(const ValueKey<String>('portable-banner')), findsOneWidget);
    expect(find.textContaining(kPortableDataFolderName), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the workflows, README and contributing guide carry the portable zip',
      () async {
    final String build =
        await File('.github/workflows/build.yml').readAsString();
    final String release =
        await File('.github/workflows/release.yml').readAsString();
    final String readmeRelease =
        await File('.github/workflows/readme-release.yml').readAsString();
    final String readme = await File('README.md').readAsString();
    final String contributing = await File('CONTRIBUTING.md').readAsString();

    expect(build, contains('fic-tracker-portable.zip'));
    expect(build, contains(kPortableMarkerName));
    expect(release, contains('FicTracker-Portable.zip'));
    expect(release, contains('fic-tracker-\$v-portable.zip'));
    expect(release, contains('SHA256SUMS.txt'));
    expect(release, contains('FicTracker-Setup.exe'));
    expect(release, contains('FicTracker.apk'));
    expect(readmeRelease, contains('FicTracker-Portable.zip'));
    expect(readmeRelease, contains('Windows portable zip'));
    expect(readmeRelease, contains('Get-FileHash'));
    expect(readme, contains('FicTracker-Portable.zip'));
    expect(readme, contains('FicTrackerData'));
    expect(contributing, contains('FicTracker-Portable.zip'));
    expect(contributing, contains(kPortableDataFolderName));
  });
}
