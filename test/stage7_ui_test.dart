/// Stage 7 UI: test restore button, What's new and Roll back entries, and the
/// Windows/Android words on the rollback screen.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/updates/rollback.dart';
import 'package:fic_tracker/core/updates/update_controller.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/backup_screen.dart';
import 'package:fic_tracker/ui/settings/rollback_screen.dart';
import 'package:fic_tracker/ui/settings/updates_section.dart';
import 'package:fic_tracker/ui/updates/whats_new_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 400}) async {
  for (int i = 0; i < rounds; i++) {
    if (finder.evaluate().isNotEmpty) {
      return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('Timed out waiting for $finder');
}

class _StubBackupService extends BackupService {
  _StubBackupService({
    required super.database,
    required super.settings,
    required super.defaultFolder,
    required this.info,
  });

  final BackupInfo info;
  int testRestoreCalls = 0;

  @override
  Future<List<BackupInfo>> listBackups({String? folder}) async =>
      <BackupInfo>[info];

  @override
  Future<BackupPreview> preview(String path, {String? password}) async =>
      BackupPreview(
        path: path,
        fileName: info.fileName,
        sizeBytes: info.sizeBytes,
        appVersion: '1.5.0-test',
        schemaVersion: 14,
        workCount: 7,
        isVerified: true,
      );

  @override
  Future<TestRestoreResult> testRestore(String path, {String? password}) async {
    testRestoreCalls++;
    return const TestRestoreResult(
      ok: true,
      workCount: 7,
      authorCount: 2,
      tagCount: 5,
      shelfCount: 1,
      settingsCount: 3,
      integrity: 'ok',
      tempDeleted: true,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Backups has Test restore and shows its result without changes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1100, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late TestLibrary library;
    late ThemeController themes;
    late _StubBackupService backups;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
      backups = _StubBackupService(
        database: library.database,
        settings: library.settings,
        defaultFolder: Directory(p.join(library.directory.path, 'backups')),
        info: BackupInfo(
          path: p.join(library.directory.path, 'backups', 'one.ficbackup'),
          createdAt: DateTime(2026, 12, 26, 10),
          sizeBytes: 1234,
          isVerified: true,
          workCount: 7,
          appVersion: '1.5.0-test',
          schemaVersion: 14,
        ),
      );
    });
    addTearDown(library.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      backupService: backups,
      home: const BackupScreen(),
    ));
    await _waitFor(tester,
        find.byKey(const ValueKey<String>('test-restore-one.ficbackup')));

    await tester
        .tap(find.byKey(const ValueKey<String>('test-restore-one.ficbackup')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('test-restore-result')));
    expect(backups.testRestoreCalls, 1);
    expect(find.byKey(const ValueKey<String>('test-restore-summary')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('test-restore-temp')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('test-restore-untouched')),
        findsOneWidget);
    expect(find.text('7'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey<String>('test-restore-close')));
    await settleAsync(tester, rounds: 20);
    expect(find.byKey(const ValueKey<String>('test-restore-result')),
        findsNothing);
  });

  testWidgets('Updates has What\'s new and Roll back buttons that open',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    late UpdateController updates;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
      updates = UpdateController(
        service: UpdateService(
          currentVersion: '1.5.0',
          client:
              MockClient((http.Request _) async => http.Response('{}', 404)),
        ),
        settings: library.settings,
        folder: Directory(p.join(library.directory.path, 'updates')),
      );
      await updates.load();
    });
    addTearDown(library.dispose);
    addTearDown(updates.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      updates: updates,
      home: Scaffold(
        body: SingleChildScrollView(child: UpdatesSection(updates: updates)),
      ),
    ));
    await settleAsync(tester);

    expect(
        find.byKey(const ValueKey<String>('whats-new-button')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('rollback-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('whats-new-button')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('whats-new-1.5.0')));
    expect(find.byType(WhatsNewScreen), findsOneWidget);

    await tester.pageBack();
    await settleAsync(tester, rounds: 20);
    await tester.tap(find.byKey(const ValueKey<String>('rollback-button')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('rollback-warning')));
    expect(find.byType(RollbackScreen), findsOneWidget);
  });

  testWidgets('rollback screen shows exact Android steps and says the limit',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
    });
    addTearDown(library.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      home: const RollbackScreen(inAppOverride: false, manualOverride: true),
    ));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('rollback-no-record')));

    expect(
        find.byKey(const ValueKey<String>('rollback-warning')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rollback-android-limit')),
        findsOneWidget);
    final Text steps = tester
        .widget<Text>(find.byKey(const ValueKey<String>('rollback-steps')));
    final String text = steps.data ?? '';
    expect(text.toLowerCase(), contains('uninstall'));
    expect(text.toLowerCase(), contains('restore'));
    expect(text.toLowerCase(), contains('downloads'));
    expect(text, contains('/releases'));
    expect(find.byKey(const ValueKey<String>('rollback-open-backups')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rollback-start')), findsNothing);
  });

  testWidgets('rollback screen on Windows shows the start button with a record',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    late String backupPath;
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
      backupPath = p.join(library.directory.path, 'before-update.ficbackup');
      await File(backupPath).writeAsString('placeholder');
      await RollbackStore(library.settings).saveLastInstall(InstallRecord(
        fromVersion: '1.4.0',
        toVersion: '1.5.0',
        backupPath: backupPath,
        at: DateTime(2026, 12, 26),
      ));
    });
    addTearDown(library.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      home: const RollbackScreen(inAppOverride: true, manualOverride: false),
    ));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('rollback-versions')));

    expect(
        find.byKey(const ValueKey<String>('rollback-start')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('rollback-android-limit')),
        findsNothing);
    expect(find.textContaining('1.4.0'), findsWidgets);
  });

  testWidgets('a failed update check shows a plain problem and report button',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    late UpdateController updates;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
      updates = UpdateController(
        service: UpdateService(
          currentVersion: '1.5.0',
          client: MockClient((http.Request _) async =>
              throw http.ClientException('offline secret details')),
        ),
        settings: library.settings,
        folder: Directory(p.join(library.directory.path, 'updates')),
      );
      await updates.load();
      await updates.check();
    });
    addTearDown(library.dispose);
    addTearDown(updates.dispose);

    expect(updates.failed, isTrue);
    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.5.0',
      updates: updates,
      home: Scaffold(
        body: SingleChildScrollView(child: UpdatesSection(updates: updates)),
      ),
    ));
    await settleAsync(tester);

    expect(
        find.byKey(const ValueKey<String>('update-problem')), findsOneWidget);
    expect(find.textContaining('Your library is safe'), findsWidgets);
    expect(find.textContaining('offline secret details'), findsNothing);
    expect(
        find.byKey(const ValueKey<String>('report-problem')), findsOneWidget);
  });
}
