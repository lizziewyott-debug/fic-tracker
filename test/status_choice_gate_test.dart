/// The real app gate opens the reading status chooser after a sync, a pause
/// and a page import, and queues a second offer that arrives while a chooser is
/// open. No network and no real AO3 page.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:fic_tracker/core/sync/sync_models.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/startup.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:fic_tracker/ui/settings/status_choice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late ProfileStore store;
  late Profile first;
  final String sampleHtml =
      File(p.join('test', 'samples', 'ao3', 'success.html')).readAsStringSync();

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fic_status_gate_test_');
    store = ProfileStore(rootFolder: root.path);
    first = await store.current();
    // Turn automatic sync off, so opening the gate never asks AO3 anything.
    final AppDatabase database =
        AppDatabase(filePath: store.libraryPath(first.id));
    await database.open();
    await SettingsDao.fromAppDatabase(database).write(
      SyncService.settingsKey,
      const SyncSettings(
        everyHours: 0,
        syncOnOpen: false,
        background: false,
        notices: false,
      ).encode(),
    );
    await database.close();
  });

  tearDown(() async {
    if (root.existsSync()) {
      await root.delete(recursive: true);
    }
  });

  /// Waits for [until], pumping frames and letting real database work run.
  Future<void> waitFor(
    WidgetTester tester,
    Finder until, {
    required String what,
  }) async {
    final Stopwatch clock = Stopwatch()..start();
    for (int i = 0; i < 1500; i++) {
      if (until.evaluate().isNotEmpty) {
        // Let the route change finish, so an old chooser is gone before the
        // next assertion counts the new one.
        await settleAsync(tester, rounds: 50);
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 10));
      if (clock.elapsed > const Duration(seconds: 30)) {
        break;
      }
    }
    fail('Did not find $what after ${clock.elapsed.inSeconds}s.');
  }

  Future<void> waitForNoChooser(WidgetTester tester) async {
    for (int i = 0; i < 250; i++) {
      if (find.byType(StatusChoiceScreen).evaluate().isEmpty) {
        await settleAsync(tester, rounds: 15);
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    fail('The status chooser stayed open.');
  }

  Future<AppScope> openGate(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProfileGate(
      store: store,
      appVersion: '1.1.0-test',
      first: first,
    ));
    // Home is the main page now. Close the tour, then open the Library.
    final Finder skip = find.byKey(const ValueKey<String>('tour-skip'));
    await waitFor(tester, skip, what: 'the tour');
    await tester.tap(skip);
    await settleAsync(tester, rounds: 20);
    final Finder library =
        find.byKey(const ValueKey<String>('rail-page-library_all'));
    await waitFor(tester, library, what: 'the Library link');
    await tester.ensureVisible(library);
    await tester.tap(library);
    await waitFor(tester, find.byType(LibraryScreen), what: 'the library');
    return tester.widget<AppScope>(find.byType(AppScope));
  }

  Future<void> closeGate(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settleAsync(tester, rounds: 20);
  }

  Future<int> insertPending(
    WidgetTester tester,
    AppScope app,
    String title,
    String ao3Id,
  ) async {
    final int? id = await tester.runAsync(() => app.workDao.insert(Work(
          title: title,
          ao3Id: ao3Id,
          readingStatus: ReadingStatus.pending,
          importSource: WorkSources.ao3Import,
        )));
    return id!;
  }

  Finder inChooser(String text) => find.descendant(
        of: find.byType(StatusChoiceScreen),
        matching: find.text(text),
      );

  Future<void> chooseStatus(
    WidgetTester tester,
    int workId,
    String label,
  ) async {
    await tester.tap(find.byKey(ValueKey<String>('status-choice-$workId')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> saveChooser(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('status-choice-save')));
    await settleAsync(tester, rounds: 40);
  }

  Future<ReadingStatus?> statusOf(
    WidgetTester tester,
    AppScope app,
    int id,
  ) async {
    final Work? work =
        await tester.runAsync<Work?>(() => app.workDao.findById(id));
    return work?.readingStatus;
  }

  Future<Set<int>> answered(WidgetTester tester, AppScope app) async {
    final Set<int>? value = await tester.runAsync(
      () => StatusChoiceStore(app.settingsDao).answered(),
    );
    return value ?? <int>{};
  }

  testWidgets(
      'the real gate opens the chooser after a sync, a pause and a page import',
      (WidgetTester tester) async {
    final AppScope app = await openGate(tester);
    final SyncService service = app.syncService!;

    // A sync outcome, as SyncService sends it when a run finishes.
    final int syncId =
        await insertPending(tester, app, 'Sync Pending Fic', '9101');
    service.onStatusChoice!(SyncOutcome(
      kind: SyncKind.routine,
      untaggedWorkIds: <int>[syncId],
    ));
    await waitFor(tester, inChooser('Sync Pending Fic'),
        what: 'the chooser after a sync');
    await chooseStatus(tester, syncId, 'Reading');
    await saveChooser(tester);
    await waitForNoChooser(tester);
    expect(await statusOf(tester, app, syncId), ReadingStatus.reading);
    expect(await answered(tester, app), contains(syncId));

    // A pause outcome, as SyncService sends it when a run pauses.
    final int pauseId =
        await insertPending(tester, app, 'Pause Pending Fic', '9102');
    service.onStatusChoice!(SyncOutcome(
      kind: SyncKind.routine,
      paused: true,
      untaggedWorkIds: <int>[pauseId],
    ));
    await waitFor(tester, inChooser('Pause Pending Fic'),
        what: 'the chooser after a pause');
    await saveChooser(tester); // Keep Pending.
    await waitForNoChooser(tester);
    expect(await statusOf(tester, app, pauseId), ReadingStatus.pending);
    expect(await answered(tester, app), contains(pauseId));

    // A real one-page import from the built-in browser. The page is the saved
    // sample, so no request is made.
    await tester.runAsync(
      () => service.importReadBookmarkPage(sampleHtml, page: 1),
    );
    final Work? imported = await tester.runAsync<Work?>(
      () => app.workDao.findByAo3Id('1234567'),
    );
    expect(imported, isNotNull);
    expect(await statusOf(tester, app, imported!.id!), ReadingStatus.pending);
    await waitFor(tester, inChooser('A Lantern in the Rain'),
        what: 'the chooser after a page import');
    await chooseStatus(tester, imported.id!, 'To Be Read');
    await saveChooser(tester);
    await waitForNoChooser(tester);
    expect(await statusOf(tester, app, imported.id!), ReadingStatus.toBeRead);
    expect(await answered(tester, app), contains(imported.id!));

    await closeGate(tester);
  });

  testWidgets('two overlapping offers open one chooser, then the queued one',
      (WidgetTester tester) async {
    final AppScope app = await openGate(tester);
    final SyncService service = app.syncService!;
    final int firstId =
        await insertPending(tester, app, 'First Overlap Fic', '9201');
    final int secondId =
        await insertPending(tester, app, 'Second Overlap Fic', '9202');

    service.onStatusChoice!(SyncOutcome(
      kind: SyncKind.routine,
      untaggedWorkIds: <int>[firstId],
    ));
    await waitFor(tester, inChooser('First Overlap Fic'),
        what: 'the first chooser');
    expect(inChooser('Second Overlap Fic'), findsNothing);

    // A second offer arrives while the first chooser is open, so it waits.
    service.onStatusChoice!(SyncOutcome(
      kind: SyncKind.routine,
      paused: true,
      untaggedWorkIds: <int>[secondId],
    ));
    await settleAsync(tester, rounds: 20);
    expect(find.byType(StatusChoiceScreen), findsOneWidget);
    expect(inChooser('First Overlap Fic'), findsOneWidget);
    expect(inChooser('Second Overlap Fic'), findsNothing);

    // Keep Pending for the first fic. The queued offer then opens.
    await saveChooser(tester);
    await waitFor(tester, inChooser('Second Overlap Fic'),
        what: 'the queued chooser');
    expect(find.byType(StatusChoiceScreen), findsOneWidget);
    expect(inChooser('First Overlap Fic'), findsNothing);

    await chooseStatus(tester, secondId, 'Reading');
    await saveChooser(tester);
    await waitForNoChooser(tester);
    expect(await statusOf(tester, app, firstId), ReadingStatus.pending);
    expect(await statusOf(tester, app, secondId), ReadingStatus.reading);
    expect(await answered(tester, app), containsAll(<int>[firstId, secondId]));

    await closeGate(tester);
  });
}
