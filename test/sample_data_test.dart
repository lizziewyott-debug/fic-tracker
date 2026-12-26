import 'package:flutter_test/flutter_test.dart';

import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';

/// The order AO3 lists tags in, and the order the sample data must keep.
const List<TagKind> _expectedKindOrder = <TagKind>[
  TagKind.fandom,
  TagKind.relationship,
  TagKind.character,
  TagKind.rating,
  TagKind.warning,
  TagKind.category,
  TagKind.freeform,
  TagKind.bookmark,
  TagKind.customLabel,
];

int _rank(TagKind kind) => _expectedKindOrder.indexOf(kind);

void main() {
  test('10,000 works generate with unique AO3 ids and sane fields', () {
    final List<Work> works = SampleData.generate(10000);

    expect(works.length, 10000);
    expect(works.map((Work w) => w.ao3Id).toSet().length, 10000);

    for (final Work work in works) {
      expect(work.title.trim().isNotEmpty, isTrue,
          reason: 'title for ${work.ao3Id}');
      expect(work.authors.isNotEmpty, isTrue,
          reason: 'authors for ${work.ao3Id}');
      expect(work.ao3Id, isNotNull);
      expect(work.wordCount, greaterThanOrEqualTo(800));
      expect(work.wordCount, lessThanOrEqualTo(400800));
      expect(work.chaptersPosted, greaterThanOrEqualTo(1));
      expect(work.chaptersTotal, greaterThanOrEqualTo(1));
      expect(work.chaptersPosted!, lessThanOrEqualTo(work.chaptersTotal!));
      expect(work.currentChapter, greaterThanOrEqualTo(1));
      expect(work.currentChapter!, lessThanOrEqualTo(work.chaptersPosted!));
      expect(work.createdAt, isNotNull);
      expect(work.updatedAt, isNotNull);
      expect(work.lastUpdated, isNotNull);
    }
  });

  test('every reading status appears', () {
    final List<Work> works = SampleData.generate(10000);
    final Set<ReadingStatus> seen =
        works.map((Work w) => w.readingStatus).toSet();
    for (final ReadingStatus status in ReadingStatus.values) {
      expect(seen.contains(status), isTrue, reason: 'missing $status');
    }
    final Set<Priority> priorities = works.map((Work w) => w.priority).toSet();
    expect(priorities.length, Priority.values.length);
  });

  test('tags keep AO3 order and the first relationship is the main pairing',
      () {
    final List<Work> works = SampleData.generate(10000);

    for (final Work work in works) {
      int previousRank = -1;
      for (final Tag tag in work.tags) {
        final int rank = _rank(tag.kind);
        expect(rank, greaterThanOrEqualTo(previousRank),
            reason: 'tag ${tag.name} (${tag.kind}) is out of order');
        previousRank = rank;
      }
      // Positions are the AO3 order and rise by one.
      for (int i = 0; i < work.tags.length; i++) {
        expect(work.tags[i].position, i);
      }
      final List<Tag> relationships = work.relationships;
      expect(relationships.isNotEmpty, isTrue);
      expect(work.mainPairing!.name, relationships.first.name);
      expect(work.fandoms.isNotEmpty, isTrue);
      expect(work.bookmarkTags.isNotEmpty, isTrue);
      // Work tags and my tags stay separate.
      expect(
        work.workTags.every((Tag t) => t.kind != TagKind.bookmark),
        isTrue,
      );
    }
  });

  test('the same seed gives the same data', () {
    final List<Work> first = SampleData.generate(200, randomSeed: 7);
    final List<Work> second = SampleData.generate(200, randomSeed: 7);
    expect(first.first.ao3Id, second.first.ao3Id);
    expect(first.first.title, second.first.title);
    expect(first.last.ao3Id, second.last.ao3Id);
    expect(first.last.title, second.last.title);
    expect(
      first.map((Work w) => w.title).toList(),
      second.map((Work w) => w.title).toList(),
    );
    // A different seed gives different data.
    final List<Work> other = SampleData.generate(200, randomSeed: 8);
    expect(
      other.map((Work w) => w.title).toList(),
      isNot(first.map((Work w) => w.title).toList()),
    );
  });

  test('generate(10000) is fast', () {
    final Stopwatch watch = Stopwatch()..start();
    final List<Work> works = SampleData.generate(10000);
    watch.stop();
    expect(works.length, 10000);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)),
        reason: 'generate(10000) took ${watch.elapsedMilliseconds} ms');
    // ignore: avoid_print
    print('generate(10000) took ${watch.elapsedMilliseconds} ms');
  });
}
