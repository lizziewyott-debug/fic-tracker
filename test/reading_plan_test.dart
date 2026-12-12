import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reading/reading_plan.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/reading/reading_plan_screen.dart';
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
  late ReadingPlanStore store;

  final DateTime today = DateTime(2026, 1, 1);

  Work fic({
    int? id,
    int chapters = 10,
    int posted = 10,
    int words = 100000,
    int? at,
    ReadingStatus status = ReadingStatus.unread,
  }) {
    return Work(
      id: id,
      title: 'A Test Fic',
      chaptersTotal: chapters,
      chaptersPosted: posted,
      wordCount: words,
      currentChapter: at,
      readingStatus: status,
    );
  }

  setUp(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_plan_test_');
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
    store = ReadingPlanStore(database, workDao);
  });

  tearDown(() async {
    revision.dispose();
    await database.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('the pace', () {
    test('counts chapters and words a day from the finish day', () {
      final PlanPace pace = store.paceFor(
        fic(),
        ReadingPlan(workId: 1, targetDate: DateTime(2026, 1, 11)),
        now: today,
      );
      expect(pace.daysLeft, 10);
      expect(pace.chaptersLeft, 10);
      expect(pace.wordsLeft, 100000);
      expect(pace.chaptersPerDay, 1);
      expect(pace.wordsPerDay, 10000);
      expect(pace.behind, isFalse);
      expect(pace.sentence, contains('10 days left'));
    });

    test('uses my place in the story', () {
      final PlanPace pace = store.paceFor(
        fic(at: 5, status: ReadingStatus.reading),
        ReadingPlan(workId: 1, targetDate: DateTime(2026, 1, 6)),
        now: today,
      );
      expect(pace.chaptersLeft, 5);
      expect(pace.wordsLeft, 50000);
      expect(pace.progress, 0.5);
      expect(pace.chaptersPerDay, 1);
    });

    test('a finished fic has nothing left', () {
      final PlanPace pace = store.paceFor(
        fic(at: 10, status: ReadingStatus.read),
        ReadingPlan(workId: 1, targetDate: DateTime(2026, 1, 2)),
        now: today,
      );
      expect(pace.chaptersLeft, 0);
      expect(pace.behind, isFalse);
      expect(pace.sentence, startsWith('Done'));
    });

    test('the finish day being here means behind', () {
      final PlanPace pace = store.paceFor(
        fic(),
        ReadingPlan(workId: 1, targetDate: today),
        now: today.add(const Duration(hours: 20)),
      );
      expect(pace.daysLeft, 0);
      expect(pace.behind, isTrue);
    });

    test('a late plan is behind, with one day of pace', () {
      final PlanPace pace = store.paceFor(
        fic(),
        ReadingPlan(workId: 1, targetDate: DateTime(2025, 12, 20)),
        now: today,
      );
      expect(pace.daysLeft, isNegative);
      expect(pace.behind, isTrue);
      expect(pace.chaptersPerDay, 10);
      expect(pace.sentence, contains('the day has passed'));
    });

    test('a paused plan is never behind', () {
      final PlanPace pace = store.paceFor(
        fic(),
        ReadingPlan(
          workId: 1,
          targetDate: DateTime(2025, 12, 20),
          paused: true,
        ),
        now: today,
      );
      expect(pace.behind, isFalse);
    });

    test('no chapter count still gives a words-a-day figure', () {
      final PlanPace pace = store.paceFor(
        fic(chapters: 0, posted: 0, words: 5000),
        ReadingPlan(workId: 1, targetDate: DateTime(2026, 1, 6)),
        now: today,
      );
      expect(pace.wordsLeft, 5000);
      expect(pace.wordsPerDay, 1000);
      expect(pace.chaptersLeft, 0);
    });
  });

  group('the store', () {
    test('saves, reads, pauses and removes a plan', () async {
      final int id = await workDao.insert(fic());
      final ReadingPlan plan =
          ReadingPlan(workId: id, targetDate: DateTime(2026, 2, 1));
      await store.save(plan);

      final ReadingPlan? read = await store.forWork(id);
      expect(read, isNotNull);
      expect(read!.targetDate, DateTime(2026, 2, 1));
      expect(read.paused, isFalse);

      await store.pause(id, true);
      expect((await store.forWork(id))!.paused, isTrue);

      await store.save(plan.copyWith(targetDate: DateTime(2026, 3, 1)));
      expect((await store.forWork(id))!.targetDate, DateTime(2026, 3, 1));

      await store.remove(id);
      expect(await store.forWork(id), isNull);
    });

    test('lists every plan by fic id', () async {
      final int a = await workDao.insert(fic());
      final int b = await workDao.insert(fic());
      await store
          .save(ReadingPlan(workId: a, targetDate: DateTime(2026, 2, 1)));
      await store
          .save(ReadingPlan(workId: b, targetDate: DateTime(2026, 2, 2)));
      final Map<int, ReadingPlan> all = await store.all();
      expect(all.keys, containsAll(<int>[a, b]));
    });

    test('lists only the late plans, and never a paused one', () async {
      final int late = await workDao.insert(fic());
      final int paused = await workDao.insert(fic());
      final int fine = await workDao.insert(fic());
      await store.save(ReadingPlan(
        workId: late,
        targetDate: DateTime.now().subtract(const Duration(days: 3)),
      ));
      await store.save(ReadingPlan(
        workId: paused,
        targetDate: DateTime.now().subtract(const Duration(days: 3)),
        paused: true,
      ));
      await store.save(ReadingPlan(
        workId: fine,
        targetDate: DateTime.now().add(const Duration(days: 10)),
      ));

      final List<(Work, ReadingPlan, PlanPace)> behind = await store.behind();
      expect(behind.map(((Work, ReadingPlan, PlanPace) item) => item.$1.id),
          <int>[late]);
    });
  });

  group('the screen', () {
    Widget buildApp(Widget home) {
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

    testWidgets('the empty list says how to make a plan',
        (WidgetTester tester) async {
      await tester.pumpWidget(buildApp(const ReadingPlanScreen()));
      await pumpWork(tester);
      expect(
        find.byKey(const ValueKey<String>('reading-plan-empty')),
        findsOneWidget,
      );
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('one fic shows the day and the pace',
        (WidgetTester tester) async {
      final int id = await tester.runAsync(() async {
        final int made = await workDao.insert(fic());
        await store.save(ReadingPlan(
          workId: made,
          targetDate: DateTime.now().add(const Duration(days: 10)),
        ));
        return made;
      }) as int;
      await tester.pumpWidget(buildApp(ReadingPlanScreen(workId: id)));
      await pumpWork(tester);

      expect(
        find.byKey(const ValueKey<String>('reading-plan-date')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('reading-plan-pace')),
        findsOneWidget,
      );
      expect(find.textContaining('chapter(s) a day'), findsWidgets);
      expect(find.text('Pause'), findsOneWidget);
    });

    testWidgets('the list shows a plan and its finish day',
        (WidgetTester tester) async {
      final int id = await tester.runAsync(() async {
        final int made = await workDao.insert(fic());
        await store.save(ReadingPlan(
          workId: made,
          targetDate: DateTime.now().add(const Duration(days: 10)),
        ));
        return made;
      }) as int;
      await tester.pumpWidget(buildApp(const ReadingPlanScreen()));
      await pumpWork(tester);

      expect(find.text('A Test Fic'), findsOneWidget);
      expect(find.textContaining('Finish by'), findsOneWidget);
      expect(find.byKey(ValueKey<String>('reading-plan-$id')), findsOneWidget);
    });
  });
}
