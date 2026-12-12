/// The first screen a new person sees: an empty library with three buttons.
///
/// Sign in, add one fic by its link, or try the demo library. None of them
/// needs a trip through Settings.
library;

import 'dart:io';

import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/library/library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late ThemeController themes;
  late ValueNotifier<int> revision;

  setUp(() async {
    library = await TestLibrary.open();
    themes = ThemeController(library.settings);
    await themes.load();
    revision = ValueNotifier<int>(0);
  });

  tearDown(() async {
    revision.dispose();
    await library.dispose();
  });

  Widget app({Future<void> Function()? onEnterDemo}) {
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
      libraryRevision: revision,
      onEnterDemo: onEnterDemo,
      downloads: parts.downloads,
      downloadQueue: parts.downloadQueue,
      downloadStore: parts.downloadStore,
      readerStore: parts.readerStore,
      child: MaterialApp(
        theme: buildAppTheme(themes.lightPalette),
        home: const Scaffold(body: LibraryScreen()),
      ),
    );
  }

  /// Lets the library read finish, so the empty state can show.
  Future<void> settle(WidgetTester tester, Finder until) async {
    for (int i = 0; i < 60; i++) {
      if (until.evaluate().isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  testWidgets('an empty library offers sign-in, a link and the demo library',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(onEnterDemo: () async {}));
    await settle(tester, find.byKey(const ValueKey<String>('empty-sign-in')));

    expect(find.text('Your library is empty'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('empty-sign-in')), findsOneWidget);
    expect(find.text('Sign in to AO3'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('empty-add-link')), findsOneWidget);
    expect(find.text('Add a fic by link'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('empty-demo')), findsOneWidget);
    expect(find.text('Try the demo library'), findsOneWidget);
  });

  testWidgets('Sign in to AO3 opens the AO3 screen, with a way back',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(onEnterDemo: () async {}));
    await settle(tester, find.byKey(const ValueKey<String>('empty-sign-in')));

    await tester.tap(find.byKey(const ValueKey<String>('empty-sign-in')));
    await settle(tester, find.text('AO3 and sync'));

    expect(find.text('AO3 and sync'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.pageBack();
    await settle(tester, find.byKey(const ValueKey<String>('empty-sign-in')));
    expect(find.byKey(const ValueKey<String>('empty-sign-in')), findsOneWidget);
  });

  testWidgets('Add a fic by link opens the quick add box',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app(onEnterDemo: () async {}));
    await settle(tester, find.byKey(const ValueKey<String>('empty-add-link')));

    await tester.tap(find.byKey(const ValueKey<String>('empty-add-link')));
    await settle(tester, find.byKey(const ValueKey<String>('quick-add-link')));

    expect(find.text('Quick add'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('quick-add-link')), findsOneWidget);

    await tester.tap(find.text('Close'));
    await settle(tester, find.byKey(const ValueKey<String>('empty-add-link')));
    expect(find.text('Quick add'), findsNothing);
  });

  testWidgets('Try the demo library asks the app for demo mode',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int asked = 0;

    await tester.pumpWidget(app(onEnterDemo: () async => asked++));
    await settle(tester, find.byKey(const ValueKey<String>('empty-demo')));

    await tester.tap(find.byKey(const ValueKey<String>('empty-demo')));
    await tester.pump();

    expect(asked, 1);
  });

  testWidgets('without a way to open demo mode, the button is not there',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await settle(tester, find.byKey(const ValueKey<String>('empty-sign-in')));

    expect(find.byKey(const ValueKey<String>('empty-demo')), findsNothing);
    expect(find.text('Try the demo library'), findsNothing);
    // The other two are still there.
    expect(find.byKey(const ValueKey<String>('empty-sign-in')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('empty-add-link')), findsOneWidget);
  });
}
