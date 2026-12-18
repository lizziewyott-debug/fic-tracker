/// Library columns, my own column values, and bulk changes with Undo.
library;

import 'package:fic_tracker/core/library/bulk_edit.dart';
import 'package:fic_tracker/core/library/library_columns.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/sync/status_choice_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late LibraryColumnStore columns;

  setUp(() async {
    library = await TestLibrary.open();
    columns = LibraryColumnStore(library.settings);
  });

  tearDown(() async {
    await library.dispose();
  });

  Future<List<Work>> seed(int count) async {
    await library.workDao.insertMany(<Work>[
      for (int i = 0; i < count; i++)
        Work(
          ao3Id: '${1000 + i}',
          title: 'Story $i',
          authors: const <Author>[],
          tags: const <Tag>[],
          readingStatus: ReadingStatus.unread,
        ),
    ]);
    return library.workDao.all();
  }

  test('the column choice starts with the default columns', () async {
    final ColumnConfig config = await columns.load();
    expect(config.visible.contains('title'), isTrue);
    expect(config.visible.contains('fandom'), isFalse);
    expect(config.order.first, 'title');
  });

  test('a column choice is kept, and an unknown column is dropped', () async {
    final ColumnConfig config = ColumnConfig.defaults().copyWith(
      visible: <String>{'title', 'fandom', 'nonsense'},
    );
    await columns.save(config);
    final ColumnConfig back = await columns.load();
    expect(back.visible.contains('fandom'), isTrue);
    expect(back.visible.contains('nonsense'), isFalse);
  });

  test('my own column value is kept and an empty value removes it', () async {
    await columns.setValue(7, 'Mood', 'cosy');
    expect((await columns.valuesFor(7))['Mood'], 'cosy');
    await columns.setValue(7, 'Mood', '  ');
    expect((await columns.valuesFor(7)).containsKey('Mood'), isFalse);
  });

  test('renaming a column moves its values and deleting forgets them',
      () async {
    final ColumnConfig config = await columns.load();
    await columns.save(config.copyWith(
      custom: <String>['Mood'],
      order: <String>[...config.order, 'custom:Mood'],
      visible: <String>{...config.visible, 'custom:Mood'},
    ));
    await columns.setValue(3, 'Mood', 'tense');
    await columns.renameColumn(await columns.load(), 'Mood', 'Feeling');
    expect((await columns.valuesFor(3))['Feeling'], 'tense');
    await columns.deleteColumn(await columns.load(), 'Feeling');
    expect((await columns.valuesFor(3)).isEmpty, isTrue);
    expect((await columns.load()).custom.isEmpty, isTrue);
  });

  test('a bulk change sets the status and rating on several works', () async {
    final List<Work> works = await seed(6);
    final BulkEditor editor =
        BulkEditor(library.database, library.workDao, columns);
    final BulkUndo? first =
        await editor.setReadingStatus(works, ReadingStatus.read);
    expect(first, isNotNull);
    await editor.setRating(works, 4);

    final List<Map<String, Object?>> rows = await library.database.db.query(
      'works',
      columns: <String>['reading_status', 'personal_rating'],
    );
    expect(rows, hasLength(6));
    expect(
      rows.every((Map<String, Object?> row) =>
          row['reading_status'] == ReadingStatus.read.dbValue),
      isTrue,
    );
    expect(
      rows.every((Map<String, Object?> row) => row['personal_rating'] == 4),
      isTrue,
    );
  });

  test('Undo puts the old status and rating back', () async {
    final List<Work> works = await seed(3);
    final BulkEditor editor =
        BulkEditor(library.database, library.workDao, columns);
    final BulkUndo? undo =
        await editor.setReadingStatus(works, ReadingStatus.dropped);
    expect(undo, isNotNull);
    await undo!.apply();
    final List<Work> back = await library.workDao.all();
    expect(back.every((Work w) => w.readingStatus == ReadingStatus.unread),
        isTrue);
  });

  test('setting Pending in the bulk edit bar counts as a status choice',
      () async {
    final List<Work> works = await seed(2);
    final BulkEditor editor =
        BulkEditor(library.database, library.workDao, columns);
    final BulkUndo? undo =
        await editor.setReadingStatus(works, ReadingStatus.pending);
    final Set<int> answered =
        await StatusChoiceStore(library.settings).answered();
    expect(answered, containsAll(works.map((Work w) => w.id!)));

    await undo!.apply();
    expect(await StatusChoiceStore(library.settings).answered(), isEmpty);
    expect(
        (await library.workDao.all())
            .every((Work w) => w.readingStatus == ReadingStatus.unread),
        isTrue);
  });

  test('a label is added once and removing it keeps every work', () async {
    final List<Work> works = await seed(4);
    final BulkEditor editor =
        BulkEditor(library.database, library.workDao, columns);
    final BulkUndo? added = await editor.addLabel(works, 'Rec to friends');
    expect(added, isNotNull);
    final List<Work> withLabel = await library.workDao.all();
    expect(
      withLabel
          .where((Work w) => w.tags.any((Tag t) => t.name == 'Rec to friends'))
          .length,
      4,
    );
    // A second add changes nothing.
    expect(await editor.addLabel(works, 'Rec to friends'), isNull);

    final BulkUndo? removed = await editor.removeLabel(works, 'Rec to friends');
    expect(removed, isNotNull);
    final List<Work> without = await library.workDao.all();
    expect(without, hasLength(4));
    expect(
      without
          .any((Work w) => w.tags.any((Tag t) => t.name == 'Rec to friends')),
      isFalse,
    );
  });

  test('a bulk change never removes a work', () async {
    final List<Work> works = await seed(5);
    final BulkEditor editor =
        BulkEditor(library.database, library.workDao, columns);
    await editor.setFavourite(works, true);
    await editor.setPriority(works, Priority.high);
    await editor.setRating(works, null);
    final List<Work> after = await library.workDao.all();
    expect(after, hasLength(5));
    expect(after.every((Work w) => w.isFavorite), isTrue);
    expect(after.every((Work w) => w.priority == Priority.high), isTrue);
  });
}
