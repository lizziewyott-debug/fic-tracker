/// The Stage 3 screens: the fandom page from a tag, the tag group editor and
/// the command palette, against a real (temporary) SQLite library.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/tags/tag_group_store.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/command/command_palette_screen.dart';
import 'package:fic_tracker/ui/tags/tag_groups_screen.dart';
import 'package:fic_tracker/ui/work/work_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao workDao;
  late SettingsDao settingsDao;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fic_stage3_test_');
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

  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (int attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }
      await settleAsync(tester, rounds: 4);
    }
  }

  Work lantern() => const Work(
        ao3Id: 'lantern-1',
        title: 'The Lantern Keeper',
        wordCount: 4200,
        readingStatus: ReadingStatus.unread,
        authors: <Author>[Author(name: 'penny_dreadful')],
        tags: <Tag>[
          Tag(name: 'Lanterns', kind: TagKind.fandom, position: 0),
          Tag(name: 'Ari/Bo', kind: TagKind.relationship, position: 1),
          Tag(name: 'Angst', kind: TagKind.freeform, position: 2),
        ],
      );

  testWidgets('a fandom tag opens its own page', (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(lantern());
    await tester.pumpWidget(harness(WorkDetailScreen(workId: id)));
    await pumpUntil(tester, find.text('Lanterns'));

    await tester.tap(find.text('Lanterns'));
    await settleAsync(tester);

    expect(find.text('Fandom: Lanterns'), findsOneWidget);
    expect(find.text('This fandom'), findsOneWidget);
    expect(find.text('The Lantern Keeper'), findsWidgets);
    expect(find.textContaining('You have finished 0%'), findsOneWidget);
  });

  testWidgets('a ship tag opens the ship page for either order',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(lantern());
    await tester.pumpWidget(harness(WorkDetailScreen(workId: id)));
    await pumpUntil(tester, find.textContaining('Ari/Bo'));

    await tester.tap(find.textContaining('Ari/Bo'));
    await settleAsync(tester);

    expect(find.text('Ship: Ari/Bo'), findsOneWidget);
    expect(find.text('This ship'), findsOneWidget);
  });

  testWidgets('a tag group is made from tags in my library',
      (WidgetTester tester) async {
    useTallSurface(tester);
    await workDao.insert(lantern());
    await tester.pumpWidget(harness(const TagGroupsScreen()));
    await pumpUntil(tester, find.text('Make a group'));

    await tester.tap(find.text('Make a group'));
    await settleAsync(tester);
    await tester.enterText(
        find.byKey(const ValueKey<String>('tag-group-name')), 'Bad feelings');
    await settleAsync(tester);
    await tester.tap(find.text('Angst').last);
    await settleAsync(tester);
    await tester.tap(find.byKey(const ValueKey<String>('tag-group-save')));
    await settleAsync(tester);

    expect(find.text('Bad feelings'), findsOneWidget);
    expect(find.text('Angst'), findsOneWidget);
    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(database).all();
    expect(groups.single.tags, <String>['Angst']);
    expect(find.textContaining('1 fics'), findsOneWidget);
  });

  testWidgets('the palette marks a fic as read and offers Undo',
      (WidgetTester tester) async {
    useTallSurface(tester);
    final int id = await workDao.insert(lantern());
    await tester.pumpWidget(harness(const CommandPaletteScreen()));
    await pumpUntil(
        tester, find.byKey(const ValueKey<String>('command-field')));

    await tester.enterText(
        find.byKey(const ValueKey<String>('command-field')), 'mark');
    await settleAsync(tester);
    await tester.tap(find.text('Mark fics as read'));
    await settleAsync(tester);

    await tester.tap(find.byKey(ValueKey<String>('command-fic-$id')).first);
    await settleAsync(tester);
    await tester.tap(find.byKey(const ValueKey<String>('command-apply')));
    await settleAsync(tester);

    final List<Map<String, Object?>> rows = await database.db.query(
      'works',
      columns: <String>['reading_status'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
    expect(rows.single['reading_status'], ReadingStatus.read.dbValue);
    expect(find.text('Undo'), findsOneWidget);
  });
}
