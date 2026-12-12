/// Theme files: the format, the checks, and the preview before a theme is
/// added.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/theme/theme_share.dart';
import 'package:fic_tracker/ui/settings/theme_share_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

AppPalette _palette({
  String name = 'Mine',
  bool dark = false,
  Color background = const Color(0xFFF4F1EA),
  Color text = const Color(0xFF1B1B1B),
  Color muted = const Color(0xFF4A4A4A),
}) {
  return AppPalette(
    id: 'custom_1',
    name: name,
    family: dark ? PaletteFamily.dark : PaletteFamily.light,
    background: background,
    surface: const Color(0xFFFFFDF8),
    surfaceAlt: const Color(0xFFE8E2D6),
    primary: const Color(0xFF6B4E2E),
    onPrimary: const Color(0xFFFFFFFF),
    text: text,
    mutedText: muted,
    border: const Color(0xFFB9AE99),
    accent: const Color(0xFF8A6A45),
    isCustom: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the theme file format', () {
    test('a theme comes back with the same colours and name', () {
      final AppPalette start = _palette(name: 'Warm paper', dark: true);

      final ThemeFileResult read = parseThemeText(encodeThemeFile(start));

      expect(read.isOk, isTrue);
      final AppPalette back = read.palette!;
      expect(back.name, 'Warm paper');
      expect(back.isDark, isTrue);
      expect(back.background.toARGB32(), start.background.toARGB32());
      expect(back.surface.toARGB32(), start.surface.toARGB32());
      expect(back.text.toARGB32(), start.text.toARGB32());
      expect(back.onPrimary.toARGB32(), start.onPrimary.toARGB32());
      expect(back.isCustom, isTrue);
    });

    test('a file from a newer app is refused, not half read', () {
      final String text = encodeThemeFile(_palette())
          .replaceFirst('"ficTrackerTheme": 1', '"ficTrackerTheme": 2');
      final ThemeFileResult read = parseThemeText(text);
      expect(read.isOk, isFalse);
      expect(read.error, contains('newer Fic Tracker'));
    });

    test('a colour that is not a colour refuses the whole file', () {
      final String text =
          encodeThemeFile(_palette()).replaceFirst('#FF4A4A4A', '#notacolour');
      final ThemeFileResult read = parseThemeText(text);
      expect(read.isOk, isFalse);
      expect(read.error, contains('colour'));
    });

    test('a name longer than 40 letters is refused', () {
      final String text = encodeThemeFile(_palette(name: 'x' * 41));
      final ThemeFileResult read = parseThemeText(text);
      expect(read.isOk, isFalse);
      expect(read.error, contains('name'));
    });

    test('plain text and a list are not theme files', () {
      expect(parseThemeText('hello there').isOk, isFalse);
      expect(parseThemeText('[]').isOk, isFalse);
      expect(parseThemeText('').isOk, isFalse);
      expect(
        parseThemeText('hello there').error,
        'This file is not a Fic Tracker theme.',
      );
    });

    test('a file with no light or dark answer is refused', () {
      final String text = encodeThemeFile(_palette())
          .replaceFirst('"isDark": false', '"isDark": "no"');
      final ThemeFileResult read = parseThemeText(text);
      expect(read.isOk, isFalse);
      expect(read.error, contains('light or dark'));
    });

    test('a six digit colour is read as a solid colour', () {
      final String text =
          encodeThemeFile(_palette()).replaceFirst('#FF1B1B1B', '#101010');
      final ThemeFileResult read = parseThemeText(text);
      expect(read.isOk, isTrue);
      expect(read.palette!.text.toARGB32(), 0xFF101010);
    });

    test('the file name is safe on Windows and Android', () {
      expect(
        themeFileName(_palette(name: 'My / Theme: 1')),
        'My-Theme-1.fictheme',
      );
      expect(themeFileName(_palette(name: '---')), 'theme.fictheme');
    });

    test('a second export never overwrites the first', () async {
      final Directory folder =
          await Directory.systemTemp.createTemp('fic_theme_share_');
      addTearDown(() => folder.delete(recursive: true));

      final String first = await writeThemeFile(_palette(), folder.path);
      final String second = await writeThemeFile(_palette(), folder.path);

      expect(File(first).existsSync(), isTrue);
      expect(File(second).existsSync(), isTrue);
      expect(second, isNot(first));
      expect(p.basename(second), 'Mine (2).fictheme');
      expect(await readThemeFile(second).then((ThemeFileResult r) => r.isOk),
          isTrue);
    });

    test('a missing file is refused with a plain sentence', () async {
      final ThemeFileResult read = await readThemeFile(
          p.join(Directory.systemTemp.path, 'missing.fictheme'));
      expect(read.isOk, isFalse);
      expect(read.error, contains('could not be read'));
    });
  });

  group('the theme file screen', () {
    late TestLibrary library;
    late ThemeController themes;

    setUp(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
    });

    tearDown(() async {
      await library.dispose();
    });

    Widget app(Widget home) {
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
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
        libraryRevision: ValueNotifier<int>(0),
        downloads: parts.downloads,
        downloadQueue: parts.downloadQueue,
        downloadStore: parts.downloadStore,
        readerStore: parts.readerStore,
        child: MaterialApp(
          theme: buildAppTheme(themes.lightPalette),
          home: home,
        ),
      );
    }

    Future<void> pumpWork(WidgetTester tester, {int rounds = 30}) async {
      for (int i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
    }

    testWidgets('a hard to read theme shows the warning, then is added',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // Black text on a black background: the contrast check must complain.
      final String text = encodeThemeFile(_palette(
        name: 'Hard to read',
        background: const Color(0xFF000000),
        text: const Color(0xFF010101),
        muted: const Color(0xFF020202),
      ));

      await tester.pumpWidget(app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => addThemeFromText(context, text),
                child: const Text('Open file'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open file'));
      await pumpWork(tester, rounds: 8);

      expect(find.text('Add "Hard to read"?'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('theme-share-warning')),
        findsOneWidget,
      );
      expect(find.textContaining('Readability warning'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('theme-share-add')));
      await pumpWork(tester, rounds: 8);

      expect(themes.customPalettes.length, 1);
      expect(themes.customPalettes.first.name, 'Hard to read');
      expect(themes.customPalettes.first.id.startsWith('custom_'), isTrue);
    });

    testWidgets('a broken file is refused with a plain message',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => addThemeFromText(context, 'not a theme'),
                child: const Text('Open file'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open file'));
      await pumpWork(tester, rounds: 8);

      expect(find.text('This file cannot be used'), findsOneWidget);
      expect(
        find.text('This file is not a Fic Tracker theme.'),
        findsOneWidget,
      );
      expect(themes.customPalettes, isEmpty);
    });

    testWidgets('a theme with a name already in use gets a new name',
        (WidgetTester tester) async {
      await tester.runAsync(() => themes.saveCustom(_palette(name: 'Mine')));

      await tester.pumpWidget(app(
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    addThemeFromText(context, encodeThemeFile(_palette())),
                child: const Text('Open file'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open file'));
      await pumpWork(tester, rounds: 8);
      await tester.tap(find.byKey(const ValueKey<String>('theme-share-add')));
      await pumpWork(tester, rounds: 8);

      final List<String> names =
          themes.customPalettes.map((AppPalette p) => p.name).toList();
      expect(names, contains('Mine'));
      expect(names, contains('Mine (2)'));
      expect(names.length, 2);
    });
  });
}
