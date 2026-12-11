/// Share files: what leaves the device, what a wrong file does, and what
/// happens to works I already have.
library;

import 'dart:convert';

import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/reviews/work_review.dart';
import 'package:fic_tracker/core/share/share_file.dart';
import 'package:fic_tracker/core/share/share_import.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Work sample({int? id, String? ao3Id = '111'}) => Work(
        id: id,
        ao3Id: ao3Id,
        title: 'Salt and Smoke',
        workUrl:
            ao3Id == null ? null : 'https://archiveofourown.org/works/$ao3Id',
        summary: 'A long winter.',
        personalRating: 4,
        notes: 'My own note. Keep it.',
        authors: <Author>[const Author(name: 'A Writer')],
        tags: <Tag>[
          const Tag(name: 'Fandom A', kind: TagKind.fandom),
          const Tag(name: 'Mine', kind: TagKind.customLabel),
        ],
      );

  test('only ticked fields are written, so notes and review stay home', () {
    final Work work = sample(id: 1);
    final String text = shareFileJson(
      works: <Work>[work],
      fields: <ShareField>{ShareField.title, ShareField.link},
      reviews: <int, WorkReview>{
        1: const WorkReview(verdict: ReviewVerdict.loved, liked: 'The end.'),
      },
    );
    expect(text.contains('My own note'), isFalse);
    expect(text.contains('The end.'), isFalse);

    final ShareFile file = decodeShareFile(text);
    expect(file.count, 1);
    final ShareEntry entry = file.entries.first;
    expect(entry.title, 'Salt and Smoke');
    expect(entry.url, 'https://archiveofourown.org/works/111');
    expect(entry.summary, isNull);
    expect(entry.tags, isEmpty);
    expect(entry.review, isNull);
    expect(file.fields, contains(ShareField.title));
  });

  test('the default ticks are title, author and link only', () {
    final Set<ShareField> on = <ShareField>{
      for (final ShareField field in ShareField.values)
        if (field.onByDefault) field,
    };
    expect(on, <ShareField>{
      ShareField.title,
      ShareField.author,
      ShareField.link,
    });
  });

  test('ticked tags, rating, labels and review come back as they went in', () {
    final String text = shareFileJson(
      works: <Work>[sample(id: 1)],
      fields: <ShareField>{
        ShareField.title,
        ShareField.tags,
        ShareField.rating,
        ShareField.labels,
        ShareField.review,
      },
      reviews: <int, WorkReview>{
        1: const WorkReview(
          verdict: ReviewVerdict.liked,
          readAgain: true,
          liked: 'Quiet.',
        ),
      },
    );
    final ShareEntry entry = decodeShareFile(text).entries.first;
    expect(
        entry.tags.map((ShareTag t) => t.name), <String>['Fandom A', 'Mine']);
    expect(entry.rating, 4);
    expect(entry.labels, <String>['Mine']);
    expect(entry.review!.verdict, ReviewVerdict.liked);
    expect(entry.review!.readAgain, isTrue);
  });

  test('a file that is not a share file is refused in plain words', () {
    expect(
      () => decodeShareFile('{"hello":"world"}'),
      throwsA(isA<ShareFileException>()),
    );
    expect(() => decodeShareFile('not json at all'),
        throwsA(isA<ShareFileException>()));
  });

  test('a file from a newer build is refused and says to update', () {
    final String text = jsonEncode(<String, Object?>{
      'format': kShareFormat,
      'version': kShareVersion + 1,
      'works': <Object?>[],
    });
    expect(
      () => decodeShareFile(text),
      throwsA(predicate((Object e) =>
          e is ShareFileException && e.message.contains('Update the app'))),
    );
  });

  late TestLibrary library;
  setUp(() async => library = await TestLibrary.open());
  tearDown(() async => library.dispose());

  Future<ShareFile> fileWith(ShareEntry entry) async => ShareFile(
        entries: <ShareEntry>[entry],
        fields: const <ShareField>{ShareField.title, ShareField.link},
      );

  test('add only adds new works and skips the ones I have', () async {
    final int mineId = await library.workDao.insert(sample());
    const ShareFile file = ShareFile(
      entries: <ShareEntry>[
        ShareEntry(
          title: 'Salt and Smoke',
          ao3Id: '111',
          url: 'https://archiveofourown.org/works/111',
        ),
        ShareEntry(
          title: 'Brand New',
          ao3Id: '999',
          url: 'https://archiveofourown.org/works/999',
        ),
      ],
      fields: <ShareField>{ShareField.title, ShareField.link},
    );
    final ShareImporter importer = ShareImporter(dao: library.workDao);
    final SharePlan plan = importer.preview(file, await library.workDao.all());
    expect(plan.addCount, 1);
    expect(plan.skipCount, 1);
    final ShareReport report =
        await importer.apply(plan, await library.workDao.all());
    expect(report.added, 1);
    expect(report.skipped, 1);
    expect(await library.workDao.all(), hasLength(2));
    expect(mineId, isPositive);
  });

  test('fill blanks fills only empty fields and keeps my notes and review',
      () async {
    final int mineId = await library.workDao.insert(sample());
    await ReviewStore(library.settings).save(
      mineId,
      const WorkReview(verdict: ReviewVerdict.loved, liked: 'Mine alone.'),
    );
    final ShareFile file = await fileWith(const ShareEntry(
      title: 'Salt and Smoke',
      author: 'Another Name',
      ao3Id: '111',
      summary: 'From my friend.',
      rating: 2,
      tags: <ShareTag>[
        ShareTag(name: 'Fandom B', kind: TagKind.fandom),
      ],
    ));
    final ShareImporter importer = ShareImporter(
      dao: library.workDao,
      reviews: await ReviewStore(library.settings).all(),
    );
    final SharePlan plan = importer.preview(
      file,
      await library.workDao.all(),
      mode: ShareMode.addAndFill,
    );
    expect(plan.fillCount, 1);
    expect(plan.candidates.single.fills, <String>['Tags']);
    final ShareReport report = await importer.apply(
      plan,
      await library.workDao.all(),
      saveReview: (int id, WorkReview review) =>
          ReviewStore(library.settings).save(id, review),
    );
    expect(report.filled, 1);
    expect(report.added, 0);

    final Work after = (await library.workDao.all()).single;
    expect(after.summary, 'A long winter.'); // Mine stays.
    expect(after.personalRating, 4); // Mine stays.
    expect(after.notes, 'My own note. Keep it.');
    expect(after.tags.map((Tag t) => t.name), contains('Fandom B'));
    expect((await ReviewStore(library.settings).forWork(mineId))!.liked,
        'Mine alone.');
  });

  test('nothing is deleted, and the report counts what happened', () async {
    await library.workDao.insert(sample());
    await library.workDao
        .insert(sample(ao3Id: '222').copyWith(title: 'Another Work', id: null));
    const ShareFile file = ShareFile(entries: <ShareEntry>[
      ShareEntry(title: 'Brand New', ao3Id: '999', url: 'https://example/999'),
      ShareEntry(title: 'Salt and Smoke', ao3Id: '111'),
    ]);
    final ShareImporter importer = ShareImporter(dao: library.workDao);
    final SharePlan plan = importer.preview(file, await library.workDao.all());
    final ShareReport report =
        await importer.apply(plan, await library.workDao.all());
    expect(report.added, 1);
    expect(report.skipped, 1);
    expect(await library.workDao.all(), hasLength(3));
  });

  test('a damaged entry is skipped and counted', () {
    const String text = '{"format":"fic-tracker-share","version":1,'
        '"works":[{"title":5},{"title":"Good Work","url":"https://example/1"}]}';
    final ShareFile file = decodeShareFile(text);
    expect(file.count, 1);
    expect(file.entries.single.title, 'Good Work');
    expect(file.skippedBadEntries, 1);
  });

  test('a file with only damaged entries is refused', () {
    const String text = '{"format":"fic-tracker-share","version":1,'
        '"works":[{"title":5},{"author":"No title"}]}';
    expect(
      () => decodeShareFile(text),
      throwsA(isA<ShareFileException>()),
    );
  });

  test('a link that is not text makes the entry bad', () {
    const String text = '{"format":"fic-tracker-share","version":1,'
        '"works":[{"title":"Good","url":7}]}';
    expect(
      () => decodeShareFile(text),
      throwsA(isA<ShareFileException>()),
    );
  });

  test('the safe field defaults live on the field', () {
    final Set<ShareField> defaults = <ShareField>{
      for (final ShareField field in ShareField.values)
        if (field.onByDefault) field,
    };
    expect(defaults, <ShareField>{
      ShareField.title,
      ShareField.author,
      ShareField.link,
    });
    expect(defaults.contains(ShareField.review), isFalse);
    expect(defaults.contains(ShareField.rating), isFalse);
  });
}
