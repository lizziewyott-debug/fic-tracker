/// Tests for the one-request AO3 sample action.
///
/// No network and no real AO3 page: a fake client gives the answer, and the
/// screen test uses a fake service.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/ao3/ao3_urls.dart';
import 'package:fic_tracker/core/ao3/diagnose/ao3_sample.dart';
import 'package:fic_tracker/core/ao3/diagnose/ao3_sample_service.dart';
import 'package:fic_tracker/core/ao3/fetch/ao3_client.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/fetch/request_gate.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/settings/ao3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_support.dart';

String _read(String name) =>
    File(p.join('test', 'samples', 'ao3', name)).readAsStringSync();

/// A reader that must never be asked for a page.
class _NeverAsked implements Ao3PageSource {
  int requests = 0;

  @override
  Future<String> page(Uri uri) async {
    requests++;
    throw Ao3NotFound(uri.toString());
  }

  @override
  Future<String> pageOfPath(String path) =>
      page(Uri.parse('${Ao3Urls.site}$path'));

  @override
  Future<String?> maybeMissingPage(Uri uri) async {
    requests++;
    return null;
  }

  @override
  Future<Ao3File> file(Uri uri) async {
    requests++;
    throw const Ao3NetworkError('A sample must not download a file.');
  }
}

class _SignedOut implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

class _SignedIn implements SessionStore {
  @override
  Future<Ao3Session?> load() async => Ao3Session(
        cookie: 'test-cookie',
        username: 'sample_reader',
        savedAt: DateTime(2026),
        lastCheckedAt: DateTime(2026),
      );

  @override
  Future<void> save(Ao3Session session) async {}

  @override
  Future<void> clear() async {}
}

/// Saves a made-up answer, so the screen test never asks AO3.
class _FakeSampleService extends Ao3SampleService {
  _FakeSampleService({
    required super.source,
    required super.folder,
    required this.outcome,
  });

  final Ao3SampleOutcome outcome;
  int calls = 0;

  @override
  Future<Ao3SampleOutcome> captureBookmarks() async {
    calls++;
    return outcome;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('one sample request', () {
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('ao3-one-sample-');
    });

    tearDown(() {
      if (folder.existsSync()) {
        folder.deleteSync(recursive: true);
      }
    });

    Ao3SampleService serviceFor({
      required String body,
      int status = 200,
      Map<String, String> headers = const <String, String>{},
      List<Uri>? asked,
    }) {
      final Ao3Client client = Ao3Client(
        session: () async => null,
        gate: RequestGate(minimumGap: Duration.zero),
        httpClient: MockClient((http.Request request) async {
          asked?.add(request.url);
          return http.Response(body, status, headers: headers);
        }),
      );
      return Ao3SampleService(
        source: client,
        folder: folder,
        username: 'sample_reader',
      );
    }

    test('a normal page is saved as one file, and only one page is read',
        () async {
      final List<Uri> asked = <Uri>[];
      final Ao3SampleOutcome outcome = await serviceFor(
        body: _read('success.html'),
        asked: asked,
      ).captureBookmarks();

      expect(outcome.saved, isTrue);
      expect(outcome.sample?.kind, Ao3AnswerKind.page);
      expect(asked.length, 1);
      expect(asked.single.path, '/users/sample_reader/bookmarks');
      expect(outcome.file!.existsSync(), isTrue);

      final Ao3Sample saved = await Ao3SampleRecorder.load(outcome.file!);
      expect(saved.status, 200);
      expect(saved.body, contains('A Lantern in the Rain'));
      expect(saved.body, isNot(contains('SAMPLE_TOKEN')));
    });

    test('a block is saved too, and no second request is made', () async {
      final List<Uri> asked = <Uri>[];
      final Ao3SampleOutcome outcome = await serviceFor(
        body: _read('blocked.html'),
        status: 403,
        asked: asked,
      ).captureBookmarks();

      expect(outcome.saved, isTrue);
      expect(outcome.sample?.kind, Ao3AnswerKind.blocked);
      expect(asked.length, 1);
    });

    test('a rate limit keeps the wait and the sample', () async {
      final Ao3SampleOutcome outcome = await serviceFor(
        body: _read('rate_limited.html'),
        status: 429,
        headers: const <String, String>{'retry-after': '600'},
      ).captureBookmarks();

      expect(outcome.sample?.kind, Ao3AnswerKind.rateLimited);
      expect(outcome.saved, isTrue);
      expect(outcome.problem, isNotNull);
    });

    test('when AO3 does not answer, no file is made', () async {
      final Ao3Client client = Ao3Client(
        session: () async => null,
        gate: RequestGate(minimumGap: Duration.zero),
        httpClient: MockClient((http.Request request) async {
          throw http.ClientException('offline');
        }),
      );
      final Ao3SampleOutcome outcome = await Ao3SampleService(
        source: client,
        folder: folder,
        username: 'sample_reader',
      ).captureBookmarks();

      expect(outcome.saved, isFalse);
      expect(outcome.problem, contains('offline'));
      expect(folder.listSync(), isEmpty);
    });

    test('a reader that cannot record says so, and asks nothing', () async {
      final _NeverAsked source = _NeverAsked();
      final Ao3SampleOutcome outcome =
          await Ao3SampleService(source: source, folder: folder)
              .captureBookmarks();

      expect(outcome.saved, isFalse);
      expect(outcome.problem, contains('cannot save'));
      expect(source.requests, 0);
    });
  });

  group('the AO3 settings page', () {
    late TestLibrary library;
    late ThemeController themes;
    late ValueNotifier<int> revision;
    late SyncService service;

    setUp(() async {
      // No separate database isolate: a widget test would wait forever for it.
      library = await TestLibrary.open(factory: databaseFactoryFfiNoIsolate);
      themes = ThemeController(library.settings);
      await themes.load();
      revision = ValueNotifier<int>(0);
      service = SyncService(
        source: _NeverAsked(),
        sessionStore: _SignedIn(),
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
      );
    });

    tearDown(() async {
      revision.dispose();
      await library.dispose();
    });

    Widget app(Widget home) => testApp(
          database: library.database,
          workDao: library.workDao,
          settings: library.settings,
          themes: themes,
          libraryRevision: revision,
          rootFolder: library.directory.path,
          syncService: service,
          home: home,
        );

    testWidgets('shows the sample action, saves once and shows the path',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final Directory folder = Directory(
        p.join(library.directory.path, 'ao3-samples'),
      )..createSync(recursive: true);
      final File file = File(p.join(folder.path, 'bookmarks-test.json'));
      // Sync I/O: an awaited file write never finishes in a widget test's
      // fake time, which would hang the test.
      file.writeAsStringSync(jsonEncode(<String, Object?>{
        'kind': 'challenge',
        'status': 403,
        'headers': <String, String>{},
        'finalUrl': 'https://archiveofourown.org/users/me/bookmarks',
        'body': '<html></html>',
      }));
      final _FakeSampleService fake = _FakeSampleService(
        source: _NeverAsked(),
        folder: folder,
        outcome: Ao3SampleOutcome(
          sample: const Ao3Sample(
            kind: Ao3AnswerKind.challenge,
            status: 403,
            headers: <String, String>{},
            finalUrl: 'https://archiveofourown.org/users/me/bookmarks',
            body: '',
          ),
          file: file,
        ),
      );

      await tester.pumpWidget(
        app(Ao3Screen(sessionStore: _SignedIn(), sampleService: fake)),
      );
      await settleAsync(tester, rounds: 40);

      expect(find.byKey(const ValueKey<String>('ao3-sample-card')),
          findsOneWidget);
      final Finder button =
          find.byKey(const ValueKey<String>('ao3-sample-button'));
      await tester.scrollUntilVisible(button, 300);
      await tester.tap(button);
      await tester.pump();
      await settleAsync(tester, rounds: 10);

      expect(fake.calls, 1);
      // The saved banner is at the top of the list, out of view after the
      // scroll, so the card itself is checked.
      expect(find.textContaining('A Cloudflare check'), findsOneWidget);
      expect(find.textContaining('Saved to:'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('ao3-sample-path')),
          findsOneWidget);
      expect(find.text(file.path), findsWidgets);
    });

    testWidgets('the button is off until I am signed in',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        app(Ao3Screen(
          sessionStore: _SignedOut(),
          sampleService: _FakeSampleService(
            source: _NeverAsked(),
            folder: Directory.systemTemp,
            outcome: const Ao3SampleOutcome(problem: 'Nothing yet'),
          ),
        )),
      );
      await settleAsync(tester, rounds: 40);
      final Finder button =
          find.byKey(const ValueKey<String>('ao3-sample-button'));
      await tester.scrollUntilVisible(button, 300);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(
        find.text('Sign in to AO3 first. A sample needs your session.'),
        findsOneWidget,
      );
    });
  });
}
