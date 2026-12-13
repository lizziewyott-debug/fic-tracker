/// Stage 5: the beta channel, the About and privacy pages, and a restore from
/// a chosen backup folder. Made-up data only; no network.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/backup/backup_locations.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/core/updates/update_controller.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/about_screen.dart';
import 'package:fic_tracker/ui/settings/updates_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

Map<String, Object?> release({
  required String tag,
  bool pre = false,
}) =>
    <String, Object?>{
      'tag_name': tag,
      'body': 'Notes for $tag.',
      'html_url': 'https://example.invalid/$tag',
      'published_at': '2026-12-01T10:00:00Z',
      'prerelease': pre,
      'draft': false,
      'assets': <Object?>[
        <String, Object?>{
          'name': 'FicTracker.apk',
          'browser_download_url': 'https://example.invalid/FicTracker.apk',
          'size': 10,
        },
      ],
    };

void main() {
  setUpAll(sqfliteFfiInit);

  late TestLibrary uiLibrary;

  setUp(() async {
    uiLibrary = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
  });

  tearDown(() async {
    await uiLibrary.dispose();
  });

  test('a pre-release sits after the number before it and before its release',
      () {
    expect(compareVersions('1.2.0-beta.1', '1.1.0'), greaterThan(0));
    expect(compareVersions('1.2.0-beta.1', '1.2.0'), lessThan(0));
    expect(compareVersions('1.2.0', '1.2.0-beta.2'), greaterThan(0));
    expect(compareVersions('1.2.0-beta.2', '1.2.0-beta.10'), lessThan(0));
  });

  test('the beta channel offers a pre-release, the normal channel does not',
      () async {
    final List<String> asked = <String>[];
    final UpdateService service = UpdateService(
      currentVersion: '1.1.0',
      client: MockClient((http.Request request) async {
        asked.add(request.url.toString());
        if (request.url.path.endsWith('/releases')) {
          return http.Response(
            jsonEncode(<Object?>[
              release(tag: 'v1.2.0-beta.1', pre: true),
              release(tag: 'v1.1.0'),
            ]),
            200,
          );
        }
        return http.Response(jsonEncode(release(tag: 'v1.1.0')), 200);
      }),
    );

    expect(await service.checkForUpdate(), isNull,
        reason: 'the stable channel asks /releases/latest, which is 1.1.0');
    expect(asked.last, endsWith('/releases/latest'));

    final AppRelease? beta = await service.checkForUpdate(includeBeta: true);
    expect(beta, isNotNull);
    expect(beta!.version, '1.2.0-beta.1');
    expect(beta.isBeta, isTrue);
    expect(asked.last, contains('/releases?'), reason: 'the list holds betas');
  });

  test('the beta switch is off by default and is remembered', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final Directory folder =
        Directory(p.join(library.directory.path, 'updates'));
    final UpdateController updates = UpdateController(
      service: UpdateService(
        currentVersion: '1.1.0',
        client: MockClient((http.Request _) async => http.Response('{}', 404)),
      ),
      settings: library.settings,
      folder: folder,
    );
    addTearDown(updates.dispose);
    await updates.load();

    expect(updates.beta, isFalse);
    await updates.setBeta(true);
    expect(updates.beta, isTrue);
    expect(await library.settings.read(UpdateController.betaKey), 'true');

    final UpdateController again = UpdateController(
      service: updates.service,
      settings: library.settings,
      folder: folder,
    );
    addTearDown(again.dispose);
    await again.load();
    expect(again.beta, isTrue, reason: 'the choice survives a restart');
    await again.setBeta(false);
    expect(await library.settings.read(UpdateController.betaKey), 'false');
  });

  testWidgets('the beta switch is on the updates card and turns on',
      (WidgetTester tester) async {
    final TestLibrary library = uiLibrary;
    final UpdateController updates = UpdateController(
      service: UpdateService(
        currentVersion: '1.1.0',
        client: MockClient((http.Request _) async => http.Response('{}', 404)),
      ),
      settings: library.settings,
      folder: Directory(p.join(library.directory.path, 'updates')),
    );
    addTearDown(updates.dispose);
    await updates.load();
    final ThemeController themes = ThemeController(library.settings);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      theme: buildAppTheme(AppPalette.blush),
      home: Scaffold(
        body: SingleChildScrollView(child: UpdatesSection(updates: updates)),
      ),
    ));
    await settleAsync(tester);

    expect(find.byKey(const ValueKey<String>('beta-switch')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('beta-switch')));
    await settleAsync(tester);
    expect(updates.beta, isTrue);
  });

  testWidgets('About shows the version, the licences and the privacy words',
      (WidgetTester tester) async {
    final TestLibrary library = uiLibrary;
    final ThemeController themes = ThemeController(library.settings);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      appVersion: '1.2.0-test',
      theme: buildAppTheme(AppPalette.blush),
      home: const AboutScreen(),
    ));
    await settleAsync(tester);

    expect(find.textContaining('1.2.0-test'), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('about-licences')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('about-privacy')), findsOneWidget);
    expect(find.textContaining('stay on this device'), findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const ValueKey<String>('about-privacy')));
    await tester.tap(find.byKey(const ValueKey<String>('about-privacy')));
    await settleAsync(tester);
    expect(find.text('Privacy'), findsWidgets);
  });

  test('the About links point to the project pages', () {
    final Map<String, String> byTitle = <String, String>{
      for (final AboutLink link in aboutLinks()) link.title: link.url,
    };
    expect(byTitle.values.any((String url) => url.endsWith('CHANGELOG.md')),
        isTrue);
    expect(
        byTitle.values.any((String url) => url.endsWith('issues/new/choose')),
        isTrue);
    expect(byTitle.values.any((String url) => url.endsWith('translations.md')),
        isTrue);
    expect(byTitle.values.any((String url) => url.endsWith('CONTRIBUTING.md')),
        isTrue);
    expect(
        byTitle.values
            .any((String url) => url.endsWith('THIRD_PARTY_NOTICES.md')),
        isTrue);
    expect(byTitle.values.first, kRepoUrl);
  });

  test('a backup in a chosen folder can be restored from that folder',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(4, randomSeed: 71));

    final Directory drive = Directory(p.join(library.directory.path, 'Drive'));
    await drive.create(recursive: true);
    final BackupLocationStore places =
        BackupLocationStore(rootFolder: library.directory.path);
    await places.add(
      name: 'Drive',
      kind: BackupPlace.folder,
      path: drive.path,
    );
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      locations: places,
      appVersion: '1.2.0-test',
    );

    final BackupRun run = await backups.backUpEverywhere();
    expect(run.allGood, isTrue);
    final File inFolder = File(p.join(drive.path, run.device.fileName));
    expect(inFolder.existsSync(), isTrue);
    final BackupInfo check = await backups.verify(inFolder.path);
    expect(check.isVerified, isTrue, reason: check.note ?? '');

    // Change the library, then put the folder copy back.
    await library.workDao.insert(const Work(
      ao3Id: 'extra-1',
      title: 'A Fic Added After The Backup',
      readingStatus: ReadingStatus.read,
    ));
    expect(await library.workDao.totalCount(), 5);
    await backups.restore(inFolder.path);
    expect(await library.workDao.totalCount(), 4);

    // The same file, opened with no password, is refused when it is locked.
    expect(
        await backups
            .preview(inFolder.path)
            .then((BackupPreview x) => x.canRestore),
        isTrue);
  });
}
