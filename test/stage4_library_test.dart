/// Stage 4 core: library layouts, grouping, remembered filters, quick-filter
/// saved searches and the deleted-only list.
library;

import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/library/library_display.dart';
import 'package:fic_tracker/core/library/library_screen_prefs.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/ui/library/saved_search_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Work _work({
  required String title,
  String? fandom,
  String? author,
  String? series,
}) =>
    Work(
      title: title,
      authors: <Author>[if (author != null) Author(name: author)],
      seriesName: series,
      tags: <Tag>[
        if (fandom != null) Tag(name: fandom, kind: TagKind.fandom),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('library grouping', () {
    final List<Work> works = <Work>[
      _work(title: 'A', fandom: 'Sea Tales', author: 'Zed', series: 'Waves'),
      _work(title: 'B', fandom: 'Sky Tales', author: 'Amy', series: 'Clouds'),
      _work(title: 'C', fandom: 'Sea Tales', author: 'Zed'),
      _work(title: 'D'),
    ];

    test('groups by first fandom, author and series', () {
      final List<LibraryGroup> byFandom =
          groupLibraryWorks(works, LibraryGroupBy.fandom);
      expect(byFandom.map((LibraryGroup g) => g.label),
          <String>['No fandom', 'Sea Tales', 'Sky Tales']);
      expect(
          byFandom
              .firstWhere((LibraryGroup g) => g.label == 'Sea Tales')
              .works
              .map((Work w) => w.title),
          <String>['A', 'C']);

      final List<LibraryGroup> byAuthor =
          groupLibraryWorks(works, LibraryGroupBy.author);
      expect(byAuthor.map((LibraryGroup g) => g.label),
          <String>['Amy', 'Unknown author', 'Zed']);

      final List<LibraryGroup> bySeries =
          groupLibraryWorks(works, LibraryGroupBy.series);
      expect(bySeries.map((LibraryGroup g) => g.label),
          <String>['Clouds', 'No series', 'Waves']);
      expect(
          bySeries
              .firstWhere((LibraryGroup g) => g.label == 'No series')
              .works
              .length,
          2);
    });

    test('none returns no headings', () {
      expect(groupLibraryWorks(works, LibraryGroupBy.none), isEmpty);
    });
  });

  group('library display and saved layouts', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('display choice saves and loads', () async {
      final LibraryDisplayStore store = LibraryDisplayStore(library.settings);
      expect((await store.loadDisplay()).rowSize, LibraryRowSize.roomy);
      expect((await store.loadDisplay()).groupBy, LibraryGroupBy.none);
      await store.saveDisplay(const LibraryDisplay(
        rowSize: LibraryRowSize.compact,
        groupBy: LibraryGroupBy.series,
      ));
      final LibraryDisplay loaded = await store.loadDisplay();
      expect(loaded.rowSize, LibraryRowSize.compact);
      expect(loaded.groupBy, LibraryGroupBy.series);
    });

    test('damaged display value falls back to defaults', () async {
      await library.settings.write(kLibraryDisplayKey, 'not json');
      await library.settings.write(kLibraryLayoutsKey, '{"wrong": true}');
      final LibraryDisplayStore store = LibraryDisplayStore(library.settings);
      expect((await store.loadDisplay()).groupBy, LibraryGroupBy.none);
      expect(await store.loadLayouts(), isEmpty);
    });

    test('saved layouts keep columns, row size and grouping', () async {
      final LibraryDisplayStore store = LibraryDisplayStore(library.settings);
      final ColumnConfig columns = ColumnConfig.defaults().copyWith(
        visible: <String>{'title', 'words', 'custom:My note'},
        custom: <String>['My note'],
        order: <String>[
          ...ColumnConfig.defaults().order,
          'custom:My note',
        ],
      );
      final SavedLibraryLayout layout = SavedLibraryLayout(
        id: 'layout-1',
        name: 'Compact by fandom',
        columns: columns,
        rowSize: LibraryRowSize.compact,
        groupBy: LibraryGroupBy.fandom,
      );
      await store.saveLayouts(<SavedLibraryLayout>[layout]);
      final List<SavedLibraryLayout> loaded = await store.loadLayouts();
      expect(loaded, hasLength(1));
      expect(loaded.single.name, 'Compact by fandom');
      expect(loaded.single.rowSize, LibraryRowSize.compact);
      expect(loaded.single.groupBy, LibraryGroupBy.fandom);
      expect(loaded.single.columns.custom, <String>['My note']);
      expect(loaded.single.columns.visible.contains('custom:My note'), isTrue);
    });
  });

  group('remembered sort and filters for each screen', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('saves and restores a full filter per screen', () async {
      final LibraryScreenPrefsStore store =
          LibraryScreenPrefsStore(library.settings);
      const WorkQuery query = WorkQuery(
        search: 'not kept',
        statuses: <ReadingStatus>{ReadingStatus.unread},
        workStatuses: <WorkStatus>{WorkStatus.wip},
        fandoms: <String>{'Sea Tales'},
        tags: <String>{'Fluff'},
        allTags: <String>{'Cozy'},
        excludedTags: <String>{'Angst'},
        bookmarkTags: <String>{'Mine'},
        excludedBookmarkTags: <String>{'Old'},
        tagMatchAll: false,
        favoritesOnly: true,
        downloadedOnly: true,
        deletedOnly: true,
        priority: Priority.high,
        sort: WorkSort.words,
        ascending: true,
      );
      await store.save('library.tbr', query);
      final WorkQuery? loaded = await store.load('library.tbr');
      expect(loaded, isNotNull);
      expect(loaded!.search, isNull);
      expect(loaded.statuses, <ReadingStatus>{ReadingStatus.unread});
      expect(loaded.workStatuses, <WorkStatus>{WorkStatus.wip});
      expect(loaded.fandoms, <String>{'Sea Tales'});
      expect(loaded.tags, <String>{'Fluff'});
      expect(loaded.allTags, <String>{'Cozy'});
      expect(loaded.excludedTags, <String>{'Angst'});
      expect(loaded.bookmarkTags, <String>{'Mine'});
      expect(loaded.excludedBookmarkTags, <String>{'Old'});
      expect(loaded.tagMatchAll, isFalse);
      expect(loaded.favoritesOnly, isTrue);
      expect(loaded.downloadedOnly, isTrue);
      expect(loaded.deletedOnly, isTrue);
      expect(loaded.priority, Priority.high);
      expect(loaded.sort, WorkSort.words);
      expect(loaded.ascending, isTrue);
      expect(await store.load('library.reading'), isNull);
    });

    test('a second screen keeps its own filter', () async {
      final LibraryScreenPrefsStore store =
          LibraryScreenPrefsStore(library.settings);
      await store.save('library.all', const WorkQuery(sort: WorkSort.title));
      await store.save('library.reading',
          const WorkQuery(statuses: <ReadingStatus>{ReadingStatus.reading}));
      expect((await store.load('library.all'))!.sort, WorkSort.title);
      expect((await store.load('library.reading'))!.statuses,
          <ReadingStatus>{ReadingStatus.reading});
    });
  });

  group('deleted-only and shared keys', () {
    late TestLibrary library;

    setUp(() async {
      library = await TestLibrary.open();
    });

    tearDown(() async {
      await library.dispose();
    });

    test('deletedOnly shows gone fics but not hidden or normal ones', () async {
      await library.workDao.insert(_work(title: 'Normal'));
      await library.workDao
          .insert(_work(title: 'Gone').copyWith(isDeletedOnAo3: true));
      await library.workDao
          .insert(_work(title: 'Hidden').copyWith(isHidden: true));
      final List<Work> gone =
          await library.workDao.list(const WorkQuery(deletedOnly: true));
      expect(gone.map((Work w) => w.title), <String>['Gone']);
      expect(
          await library.workDao.count(const WorkQuery(deletedOnly: true)), 1);
      final List<Work> normal = await library.workDao.list(const WorkQuery());
      expect(normal.map((Work w) => w.title), <String>['Normal']);
    });

    test('new settings travel in sync files', () {
      for (final String key in <String>[
        'library.display',
        'library.layouts',
        'library.screenPrefs',
        'bingo.cards',
        'bingo.templates',
        'wip.flags',
        'wip.hiatusDays',
      ]) {
        expect(kSharedSettingKeys.contains(key), isTrue, reason: key);
      }
    });

    test('saved filters keep quick filters and clear search text', () async {
      final SavedSearchStore store = SavedSearchStore(library.database.db);
      await store.add(
        'Unread WIP favourites',
        const WorkQuery(
          statuses: <ReadingStatus>{ReadingStatus.unread},
          workStatuses: <WorkStatus>{WorkStatus.wip},
          favoritesOnly: true,
          downloadedOnly: true,
          deletedOnly: true,
          fandoms: <String>{'Sea Tales'},
          tags: <String>{'Fluff'},
        ),
      );
      final SavedSearch saved = (await store.all()).single;
      final WorkQuery applied = saved.applyTo(
        const WorkQuery(search: 'old words', showDeleted: true),
      );
      expect(applied.search, isNull);
      expect(applied.statuses, <ReadingStatus>{ReadingStatus.unread});
      expect(applied.workStatuses, <WorkStatus>{WorkStatus.wip});
      expect(applied.favoritesOnly, isTrue);
      expect(applied.downloadedOnly, isTrue);
      expect(applied.deletedOnly, isTrue);
      expect(applied.fandoms, <String>{'Sea Tales'});
      expect(applied.tags, <String>{'Fluff'});
      expect(saved.summary, contains('Favourites only'));
    });

    test('old saved search rows still load', () async {
      await library.database.db.insert('saved_searches', <String, Object?>{
        'name': 'Old row',
        'filter_json': '{"allTags":["A"],"tagMatchAll":true}',
        'created_at': 10,
      });
      final SavedSearch old =
          (await SavedSearchStore(library.database.db).all()).single;
      expect(old.allTags, <String>{'A'});
      expect(old.favoritesOnly, isFalse);
      expect(old.deletedOnly, isFalse);
    });
  });
}
