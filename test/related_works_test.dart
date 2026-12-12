import 'package:fic_tracker/app.dart';
import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/ao3/related_works.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/work/related_works_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

class _FakeSource implements Ao3PageSource {
  _FakeSource(this.html);

  String html;
  final List<Uri> reads = <Uri>[];

  @override
  Future<String> page(Uri uri) async {
    reads.add(uri);
    return html;
  }

  @override
  Future<String> pageOfPath(String path) => page(Uri.parse(path));

  @override
  Future<String?> maybeMissingPage(Uri uri) async => null;

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not download files.');
}

class _FakeSession implements SessionStore {
  @override
  Future<Ao3Session?> load() async => null;

  @override
  Future<void> save(Ao3Session value) async {}

  @override
  Future<void> clear() async {}
}

const String _page = '''
<html><body>
  <div class="notes module">
    <p>Inspired by <a href="/works/222">The First Light</a> by someone.</p>
    <p>Sequel to <a href="/works/333">A Second Lamp</a>.</p>
    <p>Podfic of <a href="/works/444">Little Light</a>.</p>
    <p>Another <a href="/tags/Fluff">tag</a> and a <a href="/works/abc">bad link</a>.</p>
  </div>
  <div id="related_works" class="work">
    <h3>Works inspired by this one</h3>
    <ul class="work index group">
      <li class="work blurb group">
        <h4 class="heading"><a href="/works/555">Another Flame</a></h4>
        <a rel="author" href="/users/other">otherwriter</a>
      </li>
    </ul>
  </div>
  <div id="translations">
    <a href="/works/666">De Lamp</a>
  </div>
  <p>Outside the places: <a href="/works/777">Not related</a>.</p>
</body></html>
''';

void main() {
  group('the related works reader', () {
    test('finds each kind, in AO3 order', () {
      final ParsedRelated parsed = parseRelatedWorks(_page);
      final List<String> kinds =
          parsed.items.map((RelatedWork r) => r.kind.name).toList();
      expect(kinds, <String>[
        'inspiredBy',
        'sequel',
        'podfic',
        'inspiredBy',
        'translation',
      ]);
      expect(parsed.items.first.name, 'The First Light');
      expect(parsed.items.first.ao3Id, '222');
      expect(parsed.items.last.name, 'De Lamp');
      expect(parsed.items[1].name, 'A Second Lamp');
      expect(parsed.items[2].isPodfic, isTrue);
    });

    test('keeps the author of a fic in a list', () {
      final ParsedRelated parsed = parseRelatedWorks(_page);
      final RelatedWork flame =
          parsed.items.firstWhere((RelatedWork r) => r.ao3Id == '555');
      expect(flame.author, 'otherwriter');
    });

    test('leaves a link outside the related places alone', () {
      final ParsedRelated parsed = parseRelatedWorks(_page);
      expect(parsed.items.any((RelatedWork r) => r.ao3Id == '777'), isFalse);
    });

    test('a page with no related fics gives an empty list', () {
      final ParsedRelated parsed = parseRelatedWorks(
        '<html><body><div class="notes"><p>No links here.</p></div></body></html>',
      );
      expect(parsed.items, isEmpty);
    });

    test('the same fic twice appears once', () {
      final ParsedRelated parsed = parseRelatedWorks(
        '<html><body><div class="notes">'
        '<p>Inspired by <a href="/works/12">One</a>.</p>'
        '<p>Inspired by <a href="/works/12">One</a>.</p>'
        '</div></body></html>',
      );
      expect(parsed.items, hasLength(1));
    });

    test('a link with no words gets a plain name', () {
      final ParsedRelated parsed = parseRelatedWorks(
        '<html><body><div class="notes">'
        '<p>Sequel to <a href="/works/99"></a>.</p>'
        '</div></body></html>',
      );
      expect(parsed.items.single.name, 'Fic 99');
    });
  });

  group('the related works card', () {
    late TestLibrary library;
    late Work canonical;
    late _FakeSource source;
    late SyncService sync;

    setUp(() async {
      library = await TestLibrary.open();
      source = _FakeSource(_page);
      sync = SyncService(
        source: source,
        sessionStore: _FakeSession(),
        workDao: library.workDao,
        syncDao: SyncDao(library.database),
        settings: library.settings,
      );
      final int id = await library.workDao.insert(const Work(
        ao3Id: '111',
        title: 'The Lantern Keeper',
        readingStatus: ReadingStatus.reading,
      ));
      canonical = (await library.workDao.findById(id))!;
      await library.workDao.insert(const Work(
        ao3Id: '222',
        title: 'The First Light',
        readingStatus: ReadingStatus.read,
      ));
    });

    tearDown(() => library.dispose());

    Widget harness() {
      final TestDownloads parts = TestDownloads.forAppDatabase(
        database: library.database,
        workDao: library.workDao,
        settings: library.settings,
        rootFolder: library.directory.path,
      );
      final ThemeController themes = ThemeController(library.settings);
      return AppScope(
        database: library.database,
        workDao: library.workDao,
        settingsDao: library.settings,
        backupService: BackupService(
          database: library.database,
          settings: library.settings,
          defaultFolder: library.directory,
        ),
        themes: themes,
        rootFolder: library.directory.path,
        appVersion: '0.1.0-test',
        libraryRevision: ValueNotifier<int>(0),
        syncService: sync,
        downloads: parts.downloads,
        downloadQueue: parts.downloadQueue,
        downloadStore: parts.downloadStore,
        readerStore: parts.readerStore,
        child: MaterialApp(
          theme: buildAppTheme(AppPalette.blush),
          home: Scaffold(
            body: SingleChildScrollView(
              child: RelatedWorksCard(work: canonical),
            ),
          ),
        ),
      );
    }

    testWidgets('reads AO3 only when I press the button', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(harness());
      await tester.pump();
      expect(source.reads, isEmpty);
      expect(find.byKey(const ValueKey<String>('find-related-fics')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('find-related-fics')));
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }

      expect(source.reads, hasLength(1));
      expect(
          find.byKey(const ValueKey<String>('related-count')), findsOneWidget);
      expect(find.text('The First Light'), findsOneWidget);
      expect(find.textContaining('In your library'), findsWidgets);
      expect(find.textContaining('Read'), findsWidgets);
    });
  });
}
