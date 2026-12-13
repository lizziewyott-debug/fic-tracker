/// Stage 5: a screen shows its words from the language file, and a word with a
/// value inside keeps its shape in another language.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/i18n/strings.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/dashboard/removed_fics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

StringReader fakeFile(String? text) => (String path) async => text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;
  late SettingsDao settingsDao;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fic_stage5_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfiNoIsolate,
    );
    await database.open();
    workDao = WorkDao(database.db);
    settingsDao = SettingsDao(database.db);
    themes = ThemeController(settingsDao);
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    L10n.controller = null;
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Widget harness(Widget home) => testApp(
        database: database,
        workDao: workDao,
        settings: settingsDao,
        themes: themes,
        libraryRevision: revision,
        rootFolder: tempDir.path,
        appVersion: '1.2.0-test',
        theme: buildAppTheme(AppPalette.blush),
        home: home,
      );

  Future<LanguageController> language(String body) async {
    final LanguageController controller = LanguageController(
      settings: settingsDao,
      read: fakeFile(body),
    );
    await controller.select('zz');
    L10n.controller = controller;
    return controller;
  }

  test('a word with a place keeps its shape in another language', () async {
    await language(
        '{"screen.author.author.catalog.screen.value1_fic_could_not_be_added": '
        '"Keine {value1} Geschichte."}');
    expect(
      tr('screen.author.author.catalog.screen.value1_fic_could_not_be_added',
          <String, String>{'value1': '3'}),
      'Keine 3 Geschichte.',
    );
  });

  test('a word a language does not have stays English', () async {
    await language('{}');
    expect(tr('screen.dashboard.removed.fics.screen.fics_ao3_removed'),
        'Fics AO3 removed');
  });

  testWidgets('a screen shows the words from the language file',
      (WidgetTester tester) async {
    await language(
        '{"screen.dashboard.removed.fics.screen.fics_ao3_removed": "Von AO3 entfernt", '
        '"screen.dashboard.removed.fics.screen.fic_tracker_keeps_fic_when_ao3": '
        '"Fic Tracker behält eine Geschichte."}');
    await tester.pumpWidget(harness(const RemovedFicsScreen()));
    for (int attempt = 0; attempt < 80; attempt++) {
      if (find
          .text('Fic Tracker behält eine Geschichte.')
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await settleAsync(tester, rounds: 4);
    }
    expect(find.text('Von AO3 entfernt'), findsOneWidget);
    expect(find.text('Fic Tracker behält eine Geschichte.'), findsOneWidget);
  });
}
