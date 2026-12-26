/// Stage 6 core: cover grid display choices, saved layouts and cover colours.
library;

import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/library/cover_color.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/library/library_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cover grid display choice', () {
    test('old display JSON without a view still opens as a list', () {
      expect(const LibraryDisplay().view, LibraryView.list);
      final LibraryDisplay old = LibraryDisplay.fromJson(<String, Object?>{
        'rowSize': 'compact',
        'groupBy': 'fandom',
      });
      expect(old.view, LibraryView.list);
      expect(old.rowSize, LibraryRowSize.compact);
      expect(old.groupBy, LibraryGroupBy.fandom);

      expect(
        LibraryDisplay.fromJson(<String, Object?>{'view': 'unknown'}).view,
        LibraryView.list,
      );
    });

    test('grid view saves and loads in the display JSON', () {
      const LibraryDisplay grid = LibraryDisplay(
        view: LibraryView.grid,
        rowSize: LibraryRowSize.compact,
        groupBy: LibraryGroupBy.author,
      );
      final Map<String, Object?> json = grid.toJson();
      expect(json['view'], 'grid');
      final LibraryDisplay back = LibraryDisplay.fromJson(json);
      expect(back.view, LibraryView.grid);
      expect(back.rowSize, LibraryRowSize.compact);
      expect(back.groupBy, LibraryGroupBy.author);
    });

    test('old saved layouts default to a list and new ones keep the grid', () {
      final Map<String, Object?> old = <String, Object?>{
        'id': 'old-layout',
        'name': 'Old layout',
        'columns': ColumnConfig.defaults().toJson(),
        'rowSize': 'compact',
        'groupBy': 'series',
      };
      final SavedLibraryLayout? oldLayout = SavedLibraryLayout.fromJson(old);
      expect(oldLayout, isNotNull);
      expect(oldLayout!.view, LibraryView.list);

      final SavedLibraryLayout gridLayout = SavedLibraryLayout(
        id: 'grid-layout',
        name: 'Covers by fandom',
        columns: ColumnConfig.defaults(),
        rowSize: LibraryRowSize.roomy,
        groupBy: LibraryGroupBy.fandom,
        view: LibraryView.grid,
      );
      final SavedLibraryLayout? back =
          SavedLibraryLayout.fromJson(gridLayout.toJson());
      expect(back, isNotNull);
      expect(back!.view, LibraryView.grid);
      expect(back.groupBy, LibraryGroupBy.fandom);
    });

    test('the display store keeps the grid view in the shared settings key',
        () async {
      final TestLibrary library = await TestLibrary.open();
      addTearDown(library.dispose);
      final LibraryDisplayStore store = LibraryDisplayStore(library.settings);
      await store.saveDisplay(const LibraryDisplay(view: LibraryView.grid));
      final LibraryDisplay loaded = await store.loadDisplay();
      expect(loaded.view, LibraryView.grid);
      expect(kSharedSettingKeys, contains(kLibraryDisplayKey));
      expect(kSharedSettingKeys, contains(kLibraryLayoutsKey));
    });
  });

  group('automatic fandom cover colour', () {
    test('the same fandom always gets the same colour', () {
      expect(
          coverColorForFandom('Sea Tales'), coverColorForFandom('Sea Tales'));
      expect(coverColorForFandom('  Sea Tales  '),
          coverColorForFandom('sea tales'));
      expect(coverColorForFandom(''), coverColorForFandom(null));
    });

    test('different fandoms usually get different colours', () {
      final Set<int> colours = <int>{
        for (final String fandom in <String>[
          'Sea Tales',
          'Sky Tales',
          'Harbour Lights',
          'Forest Song',
          'Desert Road',
        ])
          coverColorForFandom(fandom).toARGB32(),
      };
      expect(colours.length, greaterThan(1));
    });

    test('white words stay readable on every cover colour', () {
      for (final String fandom in <String>[
        '',
        'Sea Tales',
        'Sky Tales',
        'Harbour Lights',
        'Yellow Sun',
        'Green Field',
        'Blue River',
        'Red Moon',
      ]) {
        final Color cover = coverColorForFandom(fandom);
        expect(contrastRatio(cover, Colors.white), greaterThanOrEqualTo(4.5),
            reason: fandom);
      }
    });
  });
}
