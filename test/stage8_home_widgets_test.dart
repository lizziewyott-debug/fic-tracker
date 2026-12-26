/// Stage 8 Home widgets with made-up data: curated Favorite tags and Fandoms.
library;

import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:fic_tracker/core/home/tag_curation.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/home/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {int rounds = 500}) async {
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

Tag _fandom(String name) => Tag(name: name, kind: TagKind.fandom);
Tag _free(String name) => Tag(name: name, kind: TagKind.freeform);

Work _work({
  required String title,
  required String ao3Id,
  required List<Tag> tags,
  ReadingStatus status = ReadingStatus.unread,
  int? rating,
  bool favorite = false,
  String? bookmarkTags,
  int words = 1000,
}) =>
    Work(
      title: title,
      ao3Id: ao3Id,
      authors: const <Author>[Author(name: 'Mira Vale')],
      tags: tags,
      readingStatus: status,
      personalRating: rating,
      isFavorite: favorite,
      bookmarkTagsAo3: bookmarkTags,
      wordCount: words,
      createdAt: DateTime(DateTime.now().year, 2, 1),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Favorite tags and Fandoms show, rank, explain and switch views',
      (WidgetTester tester) async {
    final TestLibrary library = (await tester.runAsync(TestLibrary.open))!;
    addTearDown(library.dispose);
    final ThemeController themes = ThemeController(library.settings);
    await tester.runAsync(themes.load);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);

    await tester.runAsync(() async {
      await library.workDao.insertMany(<Work>[
        _work(
          title: 'Harbor One',
          ao3Id: '801',
          tags: <Tag>[
            _fandom('Harbor Fandom'),
            _free('Slow Burn'),
            _free('Rare Tag'),
            const Tag(name: 'Comfort Read', kind: TagKind.bookmark),
            const Tag(name: 'Favourite', kind: TagKind.bookmark),
          ],
          status: ReadingStatus.read,
          rating: 5,
          favorite: true,
          bookmarkTags: 'Comfort Read, Favourite',
        ),
        _work(
          title: 'Harbor Two',
          ao3Id: '802',
          tags: <Tag>[
            _fandom('Harbor Fandom'),
            _free('Slow Burn'),
            _free('Cozy Mystery'),
            const Tag(name: 'Comfort Read', kind: TagKind.bookmark),
          ],
          status: ReadingStatus.unread,
          bookmarkTags: 'Comfort Read',
        ),
        _work(
          title: 'Sky One',
          ao3Id: '803',
          tags: <Tag>[
            _fandom('Sky Fandom'),
            _free('Slow Burn'),
            _free('Cozy Mystery'),
          ],
          status: ReadingStatus.read,
          rating: 4,
        ),
      ]);

      HomeLayout layout = HomeLayout.defaults();
      for (final HomeWidgetId id in HomeWidgetId.values) {
        if (id != HomeWidgetId.favoriteTags && id != HomeWidgetId.fandoms) {
          layout = layout.withVisible(id, false);
        }
      }
      await HomeLayoutStore(library.settings).saveLayout(layout);
    });

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: const Scaffold(body: HomeScreen()),
    ));
    await _waitFor(tester,
        find.byKey(const ValueKey<String>('home-widget-favorite_tags')));
    await _waitFor(
        tester, find.byKey(const ValueKey<String>('home-widget-fandoms')));
    await settleAsync(tester, rounds: 50);

    // Fandoms show made-up names and counts, with a rank choice.
    expect(find.byKey(const ValueKey<String>('home-fandom-Harbor Fandom')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('home-fandom-Sky Fandom')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('home-fandoms-rank')),
        findsOneWidget);
    expect(find.text('Most fics'), findsOneWidget);

    // Favorite tags keeps tags on 2+ fics, hides the rare tag, and shows the
    // counts and average rating.
    final String slowKey =
        HomeTagCuration.keyFor(TagKind.freeform, 'Slow Burn');
    final String rareKey = HomeTagCuration.keyFor(TagKind.freeform, 'Rare Tag');
    expect(find.byKey(ValueKey<String>('home-tag-$slowKey')), findsOneWidget);
    expect(find.byKey(ValueKey<String>('home-tag-$rareKey')), findsNothing);
    expect(find.text('3 fics · average rating 4.5'), findsOneWidget);

    // Why is this listed? explains the count without changing anything.
    await tester.tap(find.byKey(ValueKey<String>('home-tag-why-$slowKey')));
    await settleAsync(tester, rounds: 30);
    expect(find.textContaining('This tag is on 3 fics.'), findsOneWidget);
    await tester.tap(find.text('Close').last);
    await settleAsync(tester, rounds: 30);

    // My bookmark tags are a separate view with their own counts.
    await tester.tap(find.byKey(const ValueKey<String>('home-tags-bookmarks')));
    await settleAsync(tester, rounds: 30);
    expect(find.text('Comfort Read'), findsOneWidget);
    expect(find.text('2 fics'), findsOneWidget);

    // Pin saves a display choice in this profile, and nothing on the fic or
    // AO3 changes.
    await tester.tap(find.byKey(const ValueKey<String>('home-tags-bookmarks')));
    await settleAsync(tester, rounds: 30);
    await tester.tap(find.byKey(ValueKey<String>('home-tag-pin-$slowKey')));
    await settleAsync(tester, rounds: 60);
    final HomeTagCuration saved = (await tester
        .runAsync(() => HomeTagCurationStore(library.settings).load()))!;
    expect(saved.pinned, contains(slowKey));
    expect(tester.takeException(), isNull);
  });
}
