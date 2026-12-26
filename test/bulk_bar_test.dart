import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/library/bulk_actions.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/library/selection.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/bulk/bulk_bar.dart';
import 'package:fic_tracker/ui/bulk/bulk_history_screen.dart';
import 'package:fic_tracker/ui/bulk/trash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AppDatabase database;
  late SettingsDao settings;
  late WorkDao workDao;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_bulk_test_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    settings = SettingsDao(database.db);
    workDao = WorkDao(database.db);
    themes = ThemeController(settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<List<Work>> addWorks(int count, {int? rating}) async {
    for (int i = 1; i <= count; i++) {
      await workDao.insert(Work(title: 'Fic $i', personalRating: rating));
    }
    return workDao.all();
  }

  Widget app(Widget child) {
    final TestDownloads parts = TestDownloads.forAppDatabase(
      database: database,
      workDao: workDao,
      settings: settings,
      rootFolder: tempDir.path,
    );
    return AppScope(
      database: database,
      workDao: workDao,
      settingsDao: settings,
      backupService: BackupService(
        database: database,
        settings: settings,
        defaultFolder: Directory(p.join(tempDir.path, 'backups')),
      ),
      themes: themes,
      rootFolder: tempDir.path,
      appVersion: '0.1.0-test',
      libraryRevision: revision,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child:
          MaterialApp(theme: buildAppTheme(themes.lightPalette), home: child),
    );
  }

  /// Waits for a widget with real time, so a slow machine only makes it later.
  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    int rounds = 500,
  }) async {
    for (int i = 0; i < rounds; i++) {
      if (finder.evaluate().isNotEmpty) {
        return;
      }
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('Timed out waiting for $finder');
  }

  /// Lets real database work finish under the test clock.
  Future<void> pumpWork(WidgetTester tester, {int rounds = 40}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  /// Taps a widget that may sit below the fold, such as a sheet item.
  Future<void> tapKey(WidgetTester tester, String key) async {
    final Finder finder = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(finder);
    await tester.pump();
    final ListTile tile = tester.widget<ListTile>(finder);
    tile.onTap!();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Widget barHost(SelectionModel selection, List<Work> works) {
    return app(
      Scaffold(
        body: Column(
          children: <Widget>[
            const Expanded(child: SizedBox()),
            BulkBar(
              selection: selection,
              works: works,
              onRun: (BulkRun run) {},
              onClear: selection.clear,
            ),
          ],
        ),
      ),
    );
  }

  testWidgets('the bar shows the count and Clear empties it', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Work> works =
        await tester.runAsync(() => addWorks(3)) ?? <Work>[];
    final SelectionModel selection = SelectionModel();
    addTearDown(selection.dispose);
    for (final Work work in works) {
      selection.toggle(work.id!);
    }
    await tester.pumpWidget(barHost(selection, works));
    await tester.pump();

    expect(find.text('3 fics selected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bulk2-clear')));
    await tester.pump();
    expect(find.text('3 fics selected'), findsNothing);
  });

  testWidgets('a rating that differs shows Mixed', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Work> works = await tester.runAsync(() async {
          final List<Work> made = <Work>[];
          made.addAll(await addWorks(1, rating: 4));
          await workDao.insert(const Work(title: 'Fic 2', personalRating: 2));
          return workDao.all();
        }) ??
        <Work>[];
    final SelectionModel selection = SelectionModel();
    addTearDown(selection.dispose);
    for (final Work work in works) {
      selection.toggle(work.id!);
    }
    await tester.pumpWidget(barHost(selection, works));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('bulk2-actions')));
    await tester.pump(const Duration(milliseconds: 500));
    await tapKey(tester, 'bulk2-action-rating');

    expect(find.text('Now: Mixed'), findsOneWidget);
  });

  testWidgets('six fics ask first, five do not', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Work> six = await tester.runAsync(() => addWorks(6)) ?? <Work>[];
    final SelectionModel selection = SelectionModel();
    addTearDown(selection.dispose);
    for (final Work work in six) {
      selection.toggle(work.id!);
    }
    await tester.pumpWidget(barHost(selection, six));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('bulk2-actions')));
    await tester.pump(const Duration(milliseconds: 400));
    await tapKey(tester, 'bulk2-action-favourite');
    tester
        .widget<SimpleDialogOption>(
          find.widgetWithText(SimpleDialogOption, 'Mark as favourite'),
        )
        .onPressed!();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
        find.byKey(const ValueKey<String>('bulk-confirm-go')), findsOneWidget);
    expect(find.textContaining('6 fics?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bulk-confirm-cancel')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey<String>('bulk-confirm-go')), findsNothing);

    final List<Work> five =
        await tester.runAsync(() => workDao.all()) ?? <Work>[];
    final SelectionModel fiveSelection = SelectionModel();
    addTearDown(fiveSelection.dispose);
    for (final Work work in five.take(5)) {
      fiveSelection.toggle(work.id!);
    }
    await tester.pumpWidget(barHost(fiveSelection, five.take(5).toList()));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('bulk2-actions')));
    await tester.pump(const Duration(milliseconds: 400));
    await tapKey(tester, 'bulk2-action-favourite');
    tester
        .widget<SimpleDialogOption>(
          find.widgetWithText(SimpleDialogOption, 'Mark as favourite'),
        )
        .onPressed!();
    await pumpWork(tester);

    expect(find.byKey(const ValueKey<String>('bulk-confirm-go')), findsNothing);
    expect(find.textContaining('Changed'), findsWidgets);
  });

  testWidgets('the history screen lists a batch', (WidgetTester tester) async {
    await tester.runAsync(() async {
      await BulkHistory(settings).add(BulkHistoryEntry(
        label: 'set the reading status to Read',
        count: 12,
        at: DateTime(2026, 12, 12, 9, 30),
      ));
    });
    await tester.pumpWidget(app(const BulkHistoryScreen()));
    await pumpWork(tester);

    expect(find.text('set the reading status to Read'), findsOneWidget);
    expect(find.textContaining('12 fics'), findsOneWidget);
  });

  testWidgets('the trash shows a fic and puts it back', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<Work> works = await tester.runAsync(() async {
          await workDao.insert(const Work(title: 'Gone for now'));
          return workDao.all();
        }) ??
        <Work>[];
    await tester.runAsync(() async {
      final BulkActions actions = BulkActions(
        database: database,
        works: workDao,
        settings: settings,
        columns: LibraryColumnStore(settings),
      );
      await actions.moveToTrash(works);
    });

    await tester.pumpWidget(app(const TrashScreen()));
    await pumpWork(tester);

    expect(find.text('Gone for now'), findsOneWidget);
    expect(find.textContaining('Nothing is deleted'), findsOneWidget);

    await tester.tap(find.text('Put back'));
    await waitFor(tester, find.byKey(const ValueKey<String>('trash-note')));
    expect(find.byKey(const ValueKey<String>('trash-note')), findsOneWidget);
  });
}
