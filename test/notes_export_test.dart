/// Notes and highlights as Markdown or CSV, for one fic, a shelf or everything.
library;

import 'package:fic_tracker/core/export/notes_export.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late List<Work> works;
  late ReaderStore reader;

  setUp(() async {
    library = await TestLibrary.open();
    await library.workDao.insertMany(SampleData.generate(3, randomSeed: 81));
    // Sample data may bring its own notes; this test sets the only ones.
    await library.database.db.update('works', <String, Object?>{'notes': null});
    works = await library.workDao.all();
    reader = ReaderStore.fromAppDatabase(library.database);

    // A highlight with my note on the first fic.
    await reader.addMark(ReaderMark(
      workId: works[0].id!,
      kind: MarkKind.highlight,
      chapterIndex: 1,
      text: 'The lamp was still lit.',
      note: 'My favourite line.',
      createdAt: DateTime(2026, 2, 3),
    ));
    // A highlight with no note.
    await reader.addMark(ReaderMark(
      workId: works[1].id!,
      kind: MarkKind.highlight,
      chapterIndex: 0,
      text: 'Rain on the roof.',
      createdAt: DateTime(2026, 2, 4),
    ));
    // A private note and a private review on the first fic.
    await library.workDao.updateFields(works[0].id!, <String, Object?>{
      'notes': 'A private thought about the ending.',
    });
    await ReviewStore(library.settings).save(
      works[0].id!,
      const WorkReview(
        verdict: ReviewVerdict.loved,
        readAgain: true,
        liked: 'The quiet chapter.',
        notWorked: 'The last page felt rushed.',
      ),
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  NotesExporter exporter() => NotesExporter(
        database: library.database,
        settings: library.settings,
        works: library.workDao,
        reader: reader,
      );

  test('everything as Markdown holds the highlight and leaves private text out',
      () async {
    final NotesExportResult result = await exporter().build(
      const NotesExportRequest(
        format: NotesExportFormat.markdown,
        scope: NotesExportScope.everything,
      ),
    );

    expect(result.counts.highlights, 2);
    expect(result.counts.notes, 0);
    expect(result.counts.reviews, 0);
    expect(result.text, contains('My notes and highlights'));
    expect(result.text, contains(works[0].title));
    expect(result.text, contains('The lamp was still lit.'));
    expect(result.text, contains('My favourite line.'));
    expect(result.text, contains(works[0].workUrl ?? 'archiveofourown.org'));
    expect(
        result.text.contains('A private thought about the ending.'), isFalse);
    expect(result.text.contains('The quiet chapter.'), isFalse);
    expect(result.fileName.endsWith('.md'), isTrue);
    expect(result.preview(lines: 4).endsWith('…'), isTrue);
  });

  test('private notes and reviews are included only when chosen', () async {
    final NotesExportResult result = await exporter().build(
      const NotesExportRequest(
        format: NotesExportFormat.markdown,
        scope: NotesExportScope.everything,
        includePrivateNotes: true,
        includeReviews: true,
      ),
    );

    expect(result.counts.notes, 1);
    expect(result.counts.reviews, 1);
    expect(result.text, contains('A private thought about the ending.'));
    expect(result.text, contains('Loved it'));
    expect(result.text, contains('The quiet chapter.'));
    expect(result.text, contains('The last page felt rushed.'));
  });

  test('a CSV row per item, with quoted commas', () async {
    final NotesExportResult result = await exporter().build(
      const NotesExportRequest(
        format: NotesExportFormat.csv,
        scope: NotesExportScope.everything,
        includePrivateNotes: true,
      ),
    );

    final List<String> lines = result.text.split('\n');
    expect(lines.first, contains('Title'));
    expect(lines.first, contains('Type'));
    expect(result.fileName.endsWith('.csv'), isTrue);
    expect(result.text, contains('Highlight'));
    expect(result.text, contains('Note'));
    expect(
      result.text.contains('"The lamp was still lit."'),
      isFalse,
      reason: 'a full stop does not need quotes',
    );
    expect(result.text, contains('The lamp was still lit.'));
    expect(result.text, contains('My favourite line.'));
  });

  test('one fic, then one shelf, narrow the file', () async {
    final NotesExportResult one = await exporter().build(
      NotesExportRequest(
        format: NotesExportFormat.markdown,
        scope: NotesExportScope.fic,
        workId: works[1].id,
      ),
    );
    expect(one.counts.fics, 1);
    expect(one.text, contains('Rain on the roof.'));
    expect(one.text.contains('The lamp was still lit.'), isFalse);

    final int shelfId =
        await library.database.db.insert('shelves', <String, Object?>{
      'name': 'Quiet fics',
      'position': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await library.database.db.insert('shelf_works', <String, Object?>{
      'shelf_id': shelfId,
      'work_id': works[2].id,
      'position': 0,
      'added_at': DateTime.now().millisecondsSinceEpoch,
    });
    await reader.addMark(ReaderMark(
      workId: works[2].id!,
      kind: MarkKind.highlight,
      chapterIndex: 0,
      text: 'Only this fic is on the shelf.',
    ));

    final NotesExportResult shelf = await exporter().build(
      NotesExportRequest(
        format: NotesExportFormat.markdown,
        scope: NotesExportScope.shelf,
        shelfId: shelfId,
      ),
    );
    expect(shelf.counts.fics, 1);
    expect(shelf.text, contains('Only this fic is on the shelf.'));
    expect(shelf.text.contains('Rain on the roof.'), isFalse);
  });

  test('a bookmarks only fic makes an empty but honest file', () async {
    final NotesExportResult result = await exporter().build(
      NotesExportRequest(
        format: NotesExportFormat.csv,
        scope: NotesExportScope.fic,
        workId: works[2].id,
      ),
    );
    expect(result.counts.total, 0);
    expect(
        result.text, contains('No highlights, notes or reviews were chosen.'));
  });
}
