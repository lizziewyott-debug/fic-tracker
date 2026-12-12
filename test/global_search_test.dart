/// Global search: every kind, the blocked rules, spoilers and saved file text.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/dao/settings_dao.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/org/org_store.dart';
import 'package:fic_tracker/core/reader/reader_store.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/search/global_search.dart';
import 'package:fic_tracker/core/search/text_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  late TestLibrary library;
  late GlobalSearch search;
  late WorkDao works;
  late OrgStore org;
  late int quietId;
  late int unreadId;
  late int missingFileId;

  setUp(() async {
    library = await TestLibrary.open();
    search = GlobalSearch(library.database);
    works = library.workDao;
    org = OrgStore(library.database, works);

    quietId = await works.insert(
      const Work(
        ao3Id: '1001',
        title: 'Moonlit Tide',
        notes: 'my private note: 100% lighthouses',
        readingStatus: ReadingStatus.read,
        authors: <Author>[Author(name: 'Ada Lovelace')],
        tags: <Tag>[
          Tag(name: 'Fluff', kind: TagKind.freeform),
        ],
      ),
    );
    unreadId = await works.insert(
      const Work(
        ao3Id: '1002',
        title: 'Harbour Lights',
        authors: <Author>[Author(name: 'Grace Hopper')],
        tags: <Tag>[
          Tag(name: 'Angst', kind: TagKind.freeform),
        ],
      ),
    );
    missingFileId = await works.insert(
      const Work(
        ao3Id: '1003',
        title: 'A Lost Copy',
        authors: <Author>[Author(name: 'Nobody')],
      ),
    );

    final ReaderStore reader = ReaderStore.fromAppDatabase(library.database);
    await reader.addMark(
      ReaderMark(
        workId: quietId,
        kind: MarkKind.highlight,
        chapterIndex: 1,
        paragraphIndex: 0,
        text: 'the sea was a mirror of stars',
        note: 'beautiful line',
      ),
    );
    await ReviewStore(SettingsDao.fromAppDatabase(library.database)).save(
      quietId,
      const WorkReview(liked: 'I loved the quiet ending'),
    );
  });

  tearDown(() async {
    await library.dispose();
  });

  /// Adds one saved file for a story. A real file on disk, as the app has.
  Future<String> addFile(int workId, String name, String text) async {
    final File file = File(p.join(library.directory.path, name));
    await file.writeAsString(text);
    await library.database.db.insert(
      'downloads',
      <String, Object?>{
        'work_id': workId,
        'file_path': file.path,
        'format': 'txt',
        'size_bytes': text.length,
        'downloaded_at': DateTime.now().millisecondsSinceEpoch,
        'is_current': 1,
      },
    );
    return file.path;
  }

  test('a title, an author, a tag, a note, a quote and a review are all found',
      () async {
    expect(
      (await search.search('moonlit')).single.kind,
      SearchKind.title,
    );
    expect(
      (await search.search('lovelace')).single.kind,
      SearchKind.author,
    );
    expect(
      (await search.search('fluff')).single.kind,
      SearchKind.tag,
    );

    final SearchHit note = (await search.search('lighthouse')).single;
    expect(note.kind, SearchKind.note);
    expect(note.workId, quietId);
    expect(note.ficTitle, 'Moonlit Tide');
    expect(note.matchText, contains('[lighthouse]'));

    final SearchHit quote = (await search.search('mirror')).single;
    expect(quote.kind, SearchKind.quote);
    expect(quote.markId, isNotNull);
    expect(quote.chapter, 'Chapter 2');
    expect(quote.matchText, contains('[mirror]'));

    final SearchHit review = (await search.search('quiet ending')).single;
    expect(review.kind, SearchKind.review);
    expect(review.matchText, contains('[quiet ending]'));
  });

  test('a kind that is not asked for gives no hit', () async {
    expect(
      await search.search(
        'moonlit',
        kinds: const <SearchKind>{SearchKind.tag},
      ),
      isEmpty,
    );
  });

  test('an empty search gives nothing', () async {
    expect(await search.search('   '), isEmpty);
  });

  test('a blocked author leaves their stories out', () async {
    await org.block('author', 'Ada Lovelace');
    expect(await search.search('moonlit'), isEmpty);

    // The switch that shows hidden works brings them back.
    await org.setShowBlocked(true);
    expect((await search.search('moonlit')).single.workId, quietId);
  });

  test('a blocked tag leaves its stories out', () async {
    await org.block('tag', 'fluff');
    expect(await search.search('fluff'), isEmpty);
    // The whole story is hidden, not just the tag hit.
    expect(await search.search('moonlit'), isEmpty);
    await org.setShowBlocked(true);
    expect((await search.search('moonlit')).single.workId, quietId);
  });

  test('a hidden story and a story AO3 removed stay out, unless asked for',
      () async {
    await works.updateFields(quietId, <String, Object?>{'is_hidden': 1});
    expect(await search.search('moonlit'), isEmpty);
    expect(
      (await search.search('moonlit', includeHidden: true)).single.workId,
      quietId,
    );

    await works.updateFields(
      unreadId,
      <String, Object?>{'is_deleted_on_ao3': 1},
    );
    expect(await search.search('harbour'), isEmpty);
    expect(
      (await search.search('harbour', includeHidden: true)).single.workId,
      unreadId,
    );
  });

  test('spoiler control keeps the tag hit but hides the tag name', () async {
    await org.setSpoilers(true);
    final SearchHit hit = (await search.search('angst')).single;
    expect(hit.kind, SearchKind.tag);
    expect(hit.workId, unreadId);
    expect(hit.matchText, 'Hidden by spoiler control');
    expect(hit.matchText, isNot(contains('Angst')));
  });

  test('a story I started shows its tag even with spoiler control on',
      () async {
    await org.setSpoilers(true);
    await works.updateFields(
      unreadId,
      <String, Object?>{'reading_status': 'reading', 'current_chapter': 2},
    );
    final SearchHit hit = (await search.search('angst')).single;
    expect(hit.matchText, 'Angst');
  });

  test('saved story text is found, and the words are stored once', () async {
    await addFile(
      quietId,
      'moonlit-tide.txt',
      'The lanternkeeper walked the harbour wall at dawn.',
    );
    expect(await TextIndex(library.database).isIndexed(quietId), isFalse);
    expect(await TextIndex(library.database).unindexedFileCount(), 1);

    final SearchHit hit = (await search.search('lanternkeeper')).single;
    expect(hit.kind, SearchKind.fileText);
    expect(hit.workId, quietId);
    expect(hit.matchText, contains('[lanternkeeper]'));
    expect(await TextIndex(library.database).isIndexed(quietId), isTrue);
    expect(await TextIndex(library.database).unindexedFileCount(), 0);
  });

  test('a saved file that is gone is skipped, never fatal', () async {
    await library.database.db.insert(
      'downloads',
      <String, Object?>{
        'work_id': missingFileId,
        'file_path': p.join(library.directory.path, 'not-here.txt'),
        'format': 'txt',
        'size_bytes': 0,
        'downloaded_at': DateTime.now().millisecondsSinceEpoch,
        'is_current': 1,
      },
    );
    final TextIndexReport report =
        await TextIndex(library.database).buildMissing();
    expect(report.indexed, 0);
    expect(report.skipped, 1);
    expect(report.problems.single, contains('3'));
    expect(report.problems.single, contains('not on this device'));
  });

  test('a word with % or _ is a plain word, not a pattern', () async {
    expect((await search.search('100%')).single.workId, quietId);
    // % is a plain letter here: it matches the note that really has one.
    expect((await search.search('%')).single.workId, quietId);
    expect(await search.search('_'), isEmpty);
  });

  test('a long note gives a short snippet around the match', () async {
    final String long = '${'a ' * 100}needle${' b' * 100}';
    await works.updateFields(quietId, <String, Object?>{'notes': long});
    final SearchHit hit = (await search.search('needle')).single;
    expect(hit.matchText, contains('[needle]'));
    expect(hit.matchText.length, lessThan(150));
    expect(hit.matchText.startsWith('…'), isTrue);
    expect(hit.matchText.endsWith('…'), isTrue);
  });
}
