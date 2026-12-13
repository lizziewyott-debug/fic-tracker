/// The language layer: the English base, fallbacks, a saved choice, and one
/// menu shown in a second language.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/i18n/english_strings.dart';
import 'package:fic_tracker/core/i18n/language.dart';
import 'package:fic_tracker/core/i18n/strings.dart';
import 'package:fic_tracker/core/help/faq.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/main_screens_screen.dart';
import 'package:fic_tracker/ui/settings/language_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

/// Reads a made-up language file, so no test depends on an asset.
StringReader fakeFile(String? text) => (String path) async => text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Keys the menus and the help must have. A missing key falls back to the
  /// key itself, which would show as `main.tbr.title` on screen.
  const List<String> requiredKeys = <String>[
    'common.open',
    'common.close',
    'common.cancel',
    'common.save',
    'common.back',
    'common.tryAgain',
    'main.title',
    'main.dashboard.title',
    'main.dashboard.note',
    'main.currentlyReading.title',
    'main.currentlyReading.note',
    'main.wip.title',
    'main.wip.note',
    'main.tbr.title',
    'main.tbr.note',
    'main.goals.title',
    'main.goals.note',
    'main.stats.title',
    'main.stats.note',
    'main.bingo.title',
    'main.bingo.note',
    'settings.ao3.title',
    'settings.find.title',
    'settings.downloads.title',
    'settings.appearance.title',
    'settings.backups.title',
    'settings.data.title',
    'settings.devices.title',
    'settings.screens.title',
    'settings.help.title',
    'settings.organize.title',
    'settings.updates.title',
    'settings.about.title',
    'settings.language.title',
    'help.title',
    'help.search',
    'help.empty',
    'help.unofficial',
  ];

  group('the English base', () {
    test('en.json is valid JSON and matches the built-in words', () {
      final File file = File('assets/i18n/en.json');
      expect(file.existsSync(), isTrue,
          reason: 'assets/i18n/en.json must exist');

      final Object? decoded = jsonDecode(file.readAsStringSync());
      expect(decoded, isA<Map<String, Object?>>());
      final Map<String, Object?> data = decoded! as Map<String, Object?>;

      final Map<String, String> fromFile = <String, String>{
        for (final MapEntry<String, Object?> entry in data.entries)
          if (entry.value is String) entry.key: entry.value! as String,
      };
      // Run `python3 tool/generate_strings.py` after a change to en.json.
      expect(fromFile, kEnglishStrings);
      expect(fromFile.length, greaterThanOrEqualTo(120));
    });

    test('every menu and help key has an English word', () {
      for (final String key in requiredKeys) {
        expect(kEnglishStrings.containsKey(key), isTrue, reason: key);
      }
      for (final HelpEntry entry in kHelpEntries) {
        for (final String suffix in <String>['topic', 'title', 'body']) {
          expect(kEnglishStrings.containsKey('${entry.key}.$suffix'), isTrue,
              reason: '${entry.key}.$suffix');
        }
      }
    });

    test('the help reads well with no file at all', () {
      expect(kHelpEntries.length, 18);
      expect(searchHelp(''), kHelpEntries);
      expect(searchHelp('backup').map((HelpEntry e) => e.key),
          contains('help.backups'));
      expect(searchHelp('zzzz'), isEmpty);
      expect(kHelpEntries.first.title, 'First steps');
    });

    test('a saved code is either a short tag or English', () {
      expect(normalizeLanguageCode('de'), 'de');
      expect(normalizeLanguageCode('pt-BR'), 'pt-BR');
      expect(normalizeLanguageCode('../../etc/passwd'), 'en');
      expect(normalizeLanguageCode(''), 'en');
      expect(normalizeLanguageCode(null), 'en');
    });
  });

  group('a chosen language', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('a missing word falls back to English', () async {
      final LanguageController words = LanguageController(
        settings: library.settings,
        read: fakeFile('{"main.tbr.title": "Warteliste"}'),
      );
      await words.load();
      await words.select('de');

      expect(words.code, 'de');
      expect(words.t('main.tbr.title'), 'Warteliste');
      expect(words.t('main.goals.title'), 'Reading Goals');
      expect(words.problem, isNull);
    });

    test('a broken file shows English with a short note, and never throws',
        () async {
      final LanguageController words = LanguageController(
        settings: library.settings,
        read: fakeFile('{ this is not json'),
      );
      await words.load();
      await words.select('de');

      expect(words.problem, contains('could not be read'));
      expect(words.t('main.title'), 'Reading overview');
    });

    test('a missing file shows English with a short note', () async {
      final LanguageController words = LanguageController(
        settings: library.settings,
        read: fakeFile(null),
      );
      await words.load();
      await words.select('de');

      expect(words.problem, contains('missing'));
      expect(words.t('help.title'), 'Help');
    });

    test('a key that is not in the English file is ignored', () async {
      final LanguageController words = LanguageController(
        settings: library.settings,
        read: fakeFile('{"made.up": "nonsense", "main.title": "Start"}'),
      );
      await words.load();
      await words.select('de');

      expect(words.values.containsKey('made.up'), isFalse);
      expect(words.t('made.up'), 'made.up');
      expect(words.t('main.title'), 'Start');
    });

    test('the choice is saved and read again', () async {
      final LanguageController words = LanguageController(
        settings: library.settings,
        read: fakeFile('{"main.title": "Start"}'),
      );
      await words.load();
      expect(words.code, 'en');
      await words.select('de');

      final LanguageController again = LanguageController(
        settings: library.settings,
        read: fakeFile('{"main.title": "Start"}'),
      );
      await again.load();
      expect(again.code, 'de');
      expect(again.t('main.title'), 'Start');

      await again.select('xx!');
      expect(again.code, 'en');
      expect(again.t('main.title'), 'Reading overview');
    });
  });

  testWidgets('the language screen lists English as complete, with the guide',
      (WidgetTester tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final LanguageController words = LanguageController(
      settings: library.settings,
      read: fakeFile(null),
    );
    await tester.runAsync(words.load);

    await tester.pumpWidget(L10nScope(
      controller: words,
      child: const MaterialApp(home: LanguageScreen()),
    ));
    await tester.pump();

    expect(find.text('Language'), findsWidgets);
    expect(find.text('English'), findsOneWidget);
    expect(find.textContaining('Complete'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('language-guide-path')),
      findsOneWidget,
    );
    expect(find.textContaining('docs/translations.md'), findsWidgets);
  });

  testWidgets('a menu shows the chosen language, and changes at once',
      (WidgetTester tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final LanguageController words = LanguageController(
      settings: library.settings,
      read: fakeFile('{"main.tbr.title": "Warteliste", '
          '"common.open": "Öffnen"}'),
    );
    await tester.runAsync(() => words.select('de'));

    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);

    Widget harness() => AppScope(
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
          appVersion: 'test',
          libraryRevision: revision,
          downloads: TestDownloads.forAppDatabase(
            database: library.database,
            workDao: library.workDao,
            settings: library.settings,
            rootFolder: library.directory.path,
          ).downloads,
          downloadQueue: TestDownloads.forAppDatabase(
            database: library.database,
            workDao: library.workDao,
            settings: library.settings,
            rootFolder: library.directory.path,
          ).downloadQueue,
          downloadStore: TestDownloads.forAppDatabase(
            database: library.database,
            workDao: library.workDao,
            settings: library.settings,
            rootFolder: library.directory.path,
          ).downloadStore,
          readerStore: TestDownloads.forAppDatabase(
            database: library.database,
            workDao: library.workDao,
            settings: library.settings,
            rootFolder: library.directory.path,
          ).readerStore,
          child: MaterialApp(
            theme: buildAppTheme(themes.lightPalette),
            home: L10nScope(
              controller: words,
              child: const Scaffold(body: MainScreensScreen()),
            ),
          ),
        );

    await tester.pumpWidget(harness());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Warteliste'), findsOneWidget);
    expect(find.text('Reading Goals'), findsOneWidget);

    // Back to English: the screen redraws without a restart.
    await tester.runAsync(() => words.select('en'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('TBR List'), findsOneWidget);
    expect(find.text('Warteliste'), findsNothing);
  });
}
