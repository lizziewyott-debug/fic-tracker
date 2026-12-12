import 'package:fic_tracker/core/ao3/fetch/page_source.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/core/db/dao/sync_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/sync/sync_service.dart';
import 'package:fic_tracker/core/tags/canonical_tag.dart';
import 'package:fic_tracker/core/tags/tag_counts.dart';
import 'package:fic_tracker/core/tags/tag_merge_store.dart';
import 'package:fic_tracker/core/tags/tag_rules.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

/// A made-up tag page: AO3's main tag, and the names it treats the same.
const String kFluffPage = '<html><body>'
    '<h2 class="heading">Fluff</h2>'
    '<div class="parent listbox group">'
    '<h3 class="heading">Parent tags (more general):</h3>'
    '<ul class="tags commas index group">'
    '<li><a class="tag" href="/tags/No%20Fandom">No Fandom</a></li></ul>'
    '</div>'
    '<div class="synonym listbox group">'
    '<h3 class="heading">Tags with the same meaning:</h3>'
    '<ul class="tags commas index group">'
    '<li><a class="tag" href="/tags/Pure%20Fluff">Pure Fluff</a></li>'
    '<li><a class="tag" href="/tags/Tooth-Rotting%20Fluff">'
    'Tooth-Rotting Fluff</a></li>'
    '</ul></div></body></html>';

/// A made-up page for a name AO3 treats as a synonym.
const String kPureFluffPage = '<html><body>'
    '<h2 class="heading">Pure Fluff</h2>'
    '<div class="synonym listbox group">'
    '<h3 class="heading">This tag is a synonym of:</h3>'
    '<ul class="tags commas index group">'
    '<li><a class="tag" href="/tags/Fluff">Fluff</a></li></ul>'
    '</div></body></html>';

/// A page with no main-tag line: the tag is its own main tag.
const String kSlowBurnPage = '<html><body>'
    '<h2 class="heading">Slow Burn</h2>'
    '<h3 class="heading">Subtags:</h3>'
    '</body></html>';

/// An AO3 reader that answers with one made-up page and counts requests.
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
  Future<String?> maybeMissingPage(Uri uri) async {
    reads.add(uri);
    return html;
  }

  @override
  Future<Ao3File> file(Uri uri) async =>
      throw const Ao3NetworkError('A test does not download files.');
}

class _FakeSession implements SessionStore {
  Ao3Session? _session;

  @override
  Future<Ao3Session?> load() async => _session;

  @override
  Future<void> save(Ao3Session session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}

Work fic(String title, List<String> tags) {
  return Work(
    title: title,
    tags: <Tag>[
      for (final String name in tags) Tag(name: name, kind: TagKind.freeform),
    ],
    createdAt: DateTime(2026, 1, 2),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;
  late TagMergeStore store;
  late _FakeSource source;
  late SyncService sync;
  late CanonicalTagStore canonical;

  setUp(() async {
    library = await TestLibrary.open();
    store = TagMergeStore.fromAppDatabase(library.database);
    source = _FakeSource(kFluffPage);
    sync = SyncService(
      source: source,
      sessionStore: _FakeSession(),
      workDao: library.workDao,
      syncDao: SyncDao(library.database),
      settings: library.settings,
    );
    canonical = CanonicalTagStore(database: library.database, sync: sync);
  });

  tearDown(() async {
    await library.dispose();
  });

  group('tag groups', () {
    test('a group is saved, listed and undone', () async {
      await store.mergeTag('  Pure Fluff ', ' Fluff ');

      final List<TagMerge> groups = await store.tagMerges();
      expect(groups.length, 1);
      expect(groups.single.fromName, 'Pure Fluff');
      expect(groups.single.toName, 'Fluff');
      expect(groups.single.kind, 'tag');

      await store.unmergeTag('pure fluff');
      expect(await store.tagMerges(), isEmpty);
    });

    test('the character merge is still separate', () async {
      await store.mergeCharacters('JT Kirk', 'Jim Kirk');
      await store.mergeTag('Pure Fluff', 'Fluff');

      expect((await store.characterMerges()).keys, <String>['jt kirk']);
      expect((await store.tagGroupMap()).keys, <String>['pure fluff']);
    });

    test('a merge that would make a loop is refused', () async {
      await store.mergeTag('A', 'B');
      expect(
        () => store.mergeTag('B', 'A'),
        throwsA(isA<FormatException>()),
      );
    });

    test('the same name twice is refused', () async {
      expect(
        () => store.mergeTag('Fluff', 'fluff'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => store.mergeTag('', 'Fluff'),
        throwsA(isA<FormatException>()),
      );
    });

    test('a chain of groups points at its last name', () async {
      await store.mergeTag('A', 'B');
      await store.mergeTag('B', 'C');

      final Map<String, String> map = await store.tagGroupMap();
      expect(map['a'], 'c');
      expect(map['b'], 'c');
      expect((await store.tagMainNames())['c'], 'C');
    });

    test('the tags saved on a fic never change', () async {
      await library.workDao
          .insert(fic('A made-up fic', <String>['Pure Fluff']));
      await store.mergeTag('Pure Fluff', 'Fluff');

      final Work saved = (await library.workDao.all()).single;
      expect(
        saved.tags.map((Tag tag) => tag.name),
        <String>['Pure Fluff'],
      );
    });
  });

  group('groups in the library', () {
    setUp(() async {
      await library.workDao.insertMany(<Work>[
        fic('One', <String>['Pure Fluff', 'Angst']),
        fic('Two', <String>['Fluff']),
        fic('Three', <String>['Slow Burn']),
      ]);
      await store.mergeTag('Pure Fluff', 'Fluff');
    });

    test('a filter on the main name finds both names', () async {
      final List<Work> found = await library.workDao.list(
        const WorkQuery(tags: <String>{'Fluff'}),
      );
      expect(found.map((Work w) => w.title).toSet(), <String>{'One', 'Two'});
    });

    test('a filter on the other name finds both names too', () async {
      final List<Work> found = await library.workDao.list(
        const WorkQuery(tags: <String>{'Pure Fluff'}),
      );
      expect(found.map((Work w) => w.title).toSet(), <String>{'One', 'Two'});
    });

    test('excluding the group leaves the other fics', () async {
      final List<Work> found = await library.workDao.list(
        const WorkQuery(excludedTags: <String>{'Fluff'}),
      );
      expect(found.map((Work w) => w.title), <String>['Three']);
    });

    test('the counts join under the main name', () async {
      final List<TagCount> counts = await TagCounts.fromAppDatabase(
        library.database,
      ).ofKind(TagKind.freeform);
      final Iterable<TagCount> fluff = counts
          .where((TagCount tag) => tag.name.toLowerCase().contains('fluff'));
      expect(fluff.length, 1, reason: 'one line for the group');
      expect(fluff.single.name, 'Fluff');
      expect(fluff.single.count, 2);
    });

    test('the tag list for a filter shows the main name once', () async {
      final List<String> names = await library.workDao.tagNames(
        kind: TagKind.freeform,
      );
      expect(
        names.where((String n) => n.toLowerCase().contains('fluff')),
        <String>['Fluff'],
      );
    });

    test('the combining helper adds the counts and keeps the main name', () {
      final List<TagCount> counts = TagCounts.combineGroups(
        const <TagCount>[TagCount('Pure Fluff', 3), TagCount('Fluff', 4)],
        <String, String>{'pure fluff': 'fluff'},
        <String, String>{'fluff': 'Fluff'},
      );
      expect(counts.single.name, 'Fluff');
      expect(counts.single.count, 7);
    });
  });

  group('AO3 main tag', () {
    test('a main tag page gives the tag and its other names', () {
      final CanonicalTag tag = CanonicalTagStore.parseCanonicalTag(
        'Fluff',
        kFluffPage,
      );
      expect(tag.mainTag, 'Fluff');
      expect(tag.synonyms, <String>['Pure Fluff', 'Tooth-Rotting Fluff']);
      expect(tag.isSynonym, isFalse);
    });

    test('a page for another name gives the main tag', () {
      final CanonicalTag tag = CanonicalTagStore.parseCanonicalTag(
        'Pure Fluff',
        kPureFluffPage,
      );
      expect(tag.mainTag, 'Fluff');
      expect(tag.isSynonym, isTrue);
    });

    test('a page with no line means the tag is its own main tag', () {
      final CanonicalTag tag = CanonicalTagStore.parseCanonicalTag(
        'Slow Burn',
        kSlowBurnPage,
      );
      expect(tag.mainTag, 'Slow Burn');
      expect(tag.synonyms, isEmpty);
    });

    test('a broken page does not throw', () {
      final CanonicalTag tag = CanonicalTagStore.parseCanonicalTag(
        'Fluff',
        'not a page at all',
      );
      expect(tag.mainTag, 'Fluff');
    });

    test('the answer is kept, so the second lookup reads nothing', () async {
      expect(await canonical.cached('Fluff'), isNull);

      final CanonicalTag first = await canonical.lookup('Fluff');
      expect(first.mainTag, 'Fluff');
      expect(source.reads.length, 1);

      final CanonicalTag? kept = await canonical.cached('Fluff');
      expect(kept?.mainTag, 'Fluff');

      await canonical.lookup('  fluff ');
      expect(source.reads.length, 1, reason: 'the saved answer is used');
    });

    test('a fresh lookup reads the tag page once', () async {
      source.html = kPureFluffPage;
      final CanonicalTag tag = await canonical.refresh('Pure Fluff');
      expect(tag.mainTag, 'Fluff');
      expect(source.reads.length, 1);
      expect(source.reads.single.path, '/tags/Pure%20Fluff');
    });
  });
}
