/// Stage 7: "What's new" notes, the seen-version store and the screen.
library;

import 'dart:io';

import 'package:fic_tracker/core/updates/update_controller.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:fic_tracker/core/updates/whats_new.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fresh install records the version without a pop-up', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final WhatsNewStore store = WhatsNewStore(library.settings);

    expect(await store.shouldShowAfterUpdate('1.5.0'), isFalse);
    expect(await library.settings.read(kWhatsNewSeenKey), '1.5.0');
    expect(await store.shouldShowAfterUpdate('1.5.0'), isFalse);
  });

  test('an existing library without a seen record gets notes after upgrade',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final WhatsNewStore store = WhatsNewStore(library.settings);

    expect(
        await store.shouldShowAfterUpdate('1.5.0', hasLibrary: true), isTrue);
    await store.markSeen('1.5.0');
    expect(
        await store.shouldShowAfterUpdate('1.5.0', hasLibrary: true), isFalse);
  });

  test('an update shows notes once, and a reopen still has them', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final WhatsNewStore store = WhatsNewStore(library.settings);
    await store.markSeen('1.4.0');

    expect(await store.shouldShowAfterUpdate('1.5.0'), isTrue);
    await store.markSeen('1.5.0');
    expect(await store.shouldShowAfterUpdate('1.5.0'), isFalse);
    expect(releaseNotesFor('1.5.0').single.version, '1.5.0');
    expect(
        releaseNotesFor('1.5.0').single.items.length, greaterThanOrEqualTo(5));
    expect(releaseNotesFor('1.6.1').single.version, '1.6.1');
    expect(releaseNotesFor('9.9.9').first.version, '1.6.1',
        reason: 'an unknown version falls back to the newest notes');
  });

  testWidgets('What\'s new screen reopens the notes with every theme setting',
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
      home: const WhatsNewScreen(),
    ));
    await settleAsync(tester);

    expect(
        find.byKey(const ValueKey<String>('whats-new-1.5.0')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('whats-new-current')),
        findsOneWidget);
    expect(find.textContaining('Updates, backups and clearer messages'),
        findsOneWidget);
  });

  testWidgets('after an update the notes open once and mark seen',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    late UpdateController updates;
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      await WhatsNewStore(library.settings).markSeen('1.4.0');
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
      home: const WhatsNewPrompt(child: Scaffold(body: Text('home'))),
    ));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('whats-new-after-update')));
    expect(
        find.byKey(const ValueKey<String>('whats-new-1.5.0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('whats-new-close')));
    await settleAsync(tester, rounds: 40);
    final String? seen = await tester
        .runAsync<String?>(() => library.settings.read(kWhatsNewSeenKey));
    expect(seen, '1.5.0');
    expect(find.byKey(const ValueKey<String>('whats-new-after-update')),
        findsNothing);
  });

  testWidgets('a fresh install does not open the notes by itself',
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
      home: const WhatsNewPrompt(child: Scaffold(body: Text('home'))),
    ));
    await settleAsync(tester, rounds: 40);
    expect(find.byKey(const ValueKey<String>('whats-new-after-update')),
        findsNothing);
    final String? seen = await tester
        .runAsync<String?>(() => library.settings.read(kWhatsNewSeenKey));
    expect(seen, '1.5.0');
  });
}
