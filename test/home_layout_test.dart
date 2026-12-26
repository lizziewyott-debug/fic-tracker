/// Home layout, size, order and saved preferences.
library;

import 'package:fic_tracker/core/home/home_layout.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults show all 31 widgets in order, each with its default span', () {
    final HomeLayout layout = HomeLayout.defaults();
    expect(layout.widgets.length, HomeWidgetId.values.length);
    expect(layout.widgets.length, 31);
    expect(layout.visibleIds, HomeWidgetId.values);
    for (final HomeWidgetConfig config in layout.widgets) {
      expect(config.visible, isTrue);
      expect(config.span, config.id.defaultSpan);
      expect(config.span == 1 || config.span == 2, isTrue);
    }
  });

  test('a damaged layout falls back to the defaults', () {
    expect(HomeLayout.decode(null).visibleIds, HomeWidgetId.values);
    expect(HomeLayout.decode('not json').visibleIds, HomeWidgetId.values);
    expect(HomeLayout.decode('{"a":1}').visibleIds, HomeWidgetId.values);
  });

  test('decode keeps saved order and adds missing widgets at the end', () {
    const String raw = '[{"id":"quick_add","visible":false,"span":2},'
        '{"id":"old_widget","visible":true,"span":1},'
        '{"id":"quick_add","visible":true,"span":1},'
        '{"id":"goals","visible":true,"span":9}]';
    final HomeLayout layout = HomeLayout.decode(raw);
    expect(layout.widgets.first.id, HomeWidgetId.quickAdd);
    expect(layout.widgets.first.visible, isFalse);
    expect(layout.widgets[1].id, HomeWidgetId.goals);
    expect(layout.widgets[1].span, 2, reason: 'only 1 or 2 are allowed');
    expect(layout.widgets.length, HomeWidgetId.values.length);
    expect(layout.widgets.last.id, HomeWidgetId.collectionsChallenges);
    expect(layout.visibleIds.contains(HomeWidgetId.quickAdd), isFalse);
  });

  test('encode and decode round trip the layout', () {
    final HomeLayout layout = HomeLayout.defaults()
        .withVisible(HomeWidgetId.fandoms, false)
        .withSize(HomeWidgetId.goals, HomeWidgetSize.wide)
        .moved(HomeWidgetId.quickAdd, 0);
    final HomeLayout back = HomeLayout.decode(layout.encode());
    expect(back.visibleIds, layout.visibleIds);
    expect(back.configFor(HomeWidgetId.fandoms).visible, isFalse);
    expect(back.configFor(HomeWidgetId.goals).span, 2);
    expect(back.widgets.first.id, HomeWidgetId.quickAdd);
  });

  test('moved changes one widget place and keeps the others in order', () {
    final HomeLayout layout = HomeLayout.defaults();
    final HomeLayout moved = layout.moved(HomeWidgetId.quickAdd, 1);
    expect(moved.widgets[0].id, HomeWidgetId.continueReading);
    expect(moved.widgets[1].id, HomeWidgetId.quickAdd);
    expect(moved.widgets[2].id, HomeWidgetId.upNext);
    expect(moved.widgets.length, layout.widgets.length);
    expect(layout.moved(HomeWidgetId.quickAdd, 999).widgets.last.id,
        HomeWidgetId.quickAdd);
  });

  test('reorderVisible moves only visible widgets and hidden ones keep place',
      () {
    HomeLayout layout =
        HomeLayout.defaults().withVisible(HomeWidgetId.upNext, false);
    final List<HomeWidgetId> before = layout.visibleIds;
    final HomeLayout next = layout.reorderVisible(0, 3);
    expect(next.visibleIds[0], before[1]);
    expect(next.visibleIds[1], before[2]);
    expect(next.visibleIds[2], before[0]);
    expect(next.configFor(HomeWidgetId.upNext).visible, isFalse);
    expect(next.widgets.length, layout.widgets.length);
    // The hidden widget stays at index 1.
    expect(next.widgets[1].id, HomeWidgetId.upNext);
  });

  test('moveVisibleBy moves up and down and stops at the ends', () {
    final HomeLayout layout = HomeLayout.defaults();
    final HomeLayout down =
        layout.moveVisibleBy(HomeWidgetId.continueReading, 1);
    expect(down.visibleIds[0], HomeWidgetId.upNext);
    expect(down.visibleIds[1], HomeWidgetId.continueReading);
    expect(layout.moveVisibleBy(HomeWidgetId.continueReading, -1).visibleIds,
        layout.visibleIds);
    expect(
        layout.moveVisibleBy(HomeWidgetId.collectionsChallenges, 1).visibleIds,
        layout.visibleIds);
  });

  test('preferences default safely and round trip', () {
    const HomePreferences defaults = HomePreferences();
    expect(defaults.compact, isFalse);
    expect(defaults.eInk, isFalse);
    expect(defaults.hideTitles, isFalse);
    expect(defaults.showDropTags, isFalse);
    expect(defaults.contentMixHidden, isFalse);
    expect(defaults.fandomRank, FandomRank.count);
    expect(defaults.tagMinFics, 2);

    final HomePreferences prefs = defaults.copyWith(
      compact: true,
      eInk: true,
      hideTitles: true,
      showDropTags: true,
      contentMixHidden: true,
      fandomRank: FandomRank.averageRating,
      tagMinFics: 4,
    );
    final HomePreferences back = HomePreferences.decode(prefs.encode());
    expect(back.compact, isTrue);
    expect(back.eInk, isTrue);
    expect(back.hideTitles, isTrue);
    expect(back.showDropTags, isTrue);
    expect(back.contentMixHidden, isTrue);
    expect(back.fandomRank, FandomRank.averageRating);
    expect(back.tagMinFics, 4);
    expect(HomePreferences.decode('broken').compact, isFalse);
    expect(HomePreferences.decode('{"minFics":0}').tagMinFics, 2);
  });

  test('store saves and resets the layout per settings table', () async {
    final TestLibrary lib = await TestLibrary.open();
    addTearDown(lib.dispose);
    final HomeLayoutStore store = HomeLayoutStore(lib.settings);
    expect((await store.loadLayout()).visibleIds, HomeWidgetId.values);

    final HomeLayout changed = HomeLayout.defaults()
        .withVisible(HomeWidgetId.fandoms, false)
        .moved(HomeWidgetId.goals, 0);
    await store.saveLayout(changed);
    final HomeLayout loaded = await store.loadLayout();
    expect(loaded.visibleIds, changed.visibleIds);
    expect(loaded.widgets.first.id, HomeWidgetId.goals);

    await store.savePreferences(
        const HomePreferences().copyWith(compact: true, tagMinFics: 5));
    final HomePreferences prefs = await store.loadPreferences();
    expect(prefs.compact, isTrue);
    expect(prefs.tagMinFics, 5);

    await store.resetLayout();
    expect((await store.loadLayout()).widgets.first.id,
        HomeWidgetId.continueReading);
    expect((await store.loadLayout()).visibleIds, HomeWidgetId.values);
    // Preferences stay when only the layout is reset.
    expect((await store.loadPreferences()).compact, isTrue);
  });

  test('every widget has a title key and name', () {
    for (final HomeWidgetId id in HomeWidgetId.values) {
      expect(id.titleKey, startsWith('home.widget.'));
      expect(id.titleKey, endsWith('.title'));
      expect(id.key, isNotEmpty);
    }
    expect(HomeWidgetId.values.map((HomeWidgetId w) => w.key).toSet().length,
        HomeWidgetId.values.length);
  });
}
