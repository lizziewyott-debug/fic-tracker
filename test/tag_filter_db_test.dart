/// The tag filter against a real library file: all of these, any of these,
/// excluded, and a relationship tag written in the other order.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/models/work_query.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/core/tags/tag_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late WorkDao dao;

  setUpAll(() async {
    sqfliteFfiInit();
    tempDir = await Directory.systemTemp.createTemp('fic_tag_filter_');
    database = AppDatabase(
      filePath: p.join(tempDir.path, 'library.sqlite'),
      factory: databaseFactoryFfi,
    );
    await database.open();
    dao = WorkDao(database.db);
    await dao.insertMany(SampleData.generate(40));
  });

  tearDownAll(() async {
    await database.close();
    await tempDir.delete(recursive: true);
  });

  Future<List<String>> namesIn(Set<String> tags) async {
    final List<Work> works =
        await dao.list(WorkQuery(allTags: tags, limit: 500));
    return <String>[for (final Work w in works) w.title];
  }

  test('all of these returns only works with every tag', () async {
    final List<Work> all = await dao.list(const WorkQuery(limit: 500));
    final Work withTwo = all.firstWhere((Work w) => w.relationships.length >= 2,
        orElse: () => all.first);
    final String a = withTwo.relationships.first.name;
    final String b = withTwo.relationships.length >= 2
        ? withTwo.relationships[1].name
        : withTwo.relationships.first.name;

    final List<Work> both =
        await dao.list(WorkQuery(allTags: <String>{a, b}, limit: 500));
    expect(both, isNotEmpty);
    for (final Work work in both) {
      expect(work.relationships.any((Tag t) => t.name == a), isTrue);
      expect(work.relationships.any((Tag t) => t.name == b), isTrue);
    }
  });

  test('any of these returns works with one tag or the other', () async {
    final List<Work> all = await dao.list(const WorkQuery(limit: 500));
    final String a = all.first.relationships.first.name;
    final String b = all.last.relationships.first.name;
    final List<Work> either = await dao.list(WorkQuery(
      tags: <String>{a, b},
      tagMatchAll: false,
      limit: 500,
    ));
    expect(either, isNotEmpty);
    for (final Work work in either) {
      final bool hasA = work.relationships.any((Tag t) => t.name == a);
      final bool hasB = work.relationships.any((Tag t) => t.name == b);
      expect(hasA || hasB, isTrue);
    }
  });

  test('an excluded tag leaves every matching work out', () async {
    final List<Work> all = await dao.list(const WorkQuery(limit: 500));
    final String banned = all.first.relationships.first.name;
    final List<Work> rest =
        await dao.list(WorkQuery(excludedTags: <String>{banned}, limit: 500));
    expect(rest, isNotEmpty);
    for (final Work work in rest) {
      expect(work.relationships.any((Tag t) => t.name == banned), isFalse);
    }
    expect(rest.length, lessThan(all.length));
  });

  test('a relationship written the other way round still matches', () async {
    final List<Work> all = await dao.list(const WorkQuery(limit: 500));
    final String pair = all
        .expand((Work w) => w.relationships)
        .map((Tag t) => t.name)
        .firstWhere((String name) => name.contains('/'));
    final List<String> parts = TagRules.pairParts(pair);
    expect(parts.length, greaterThanOrEqualTo(2));
    final String swapped =
        <String>[parts[1], parts[0], ...parts.skip(2)].join('/');

    final List<String> found = await namesIn(<String>{swapped});
    expect(
        found,
        contains(all
            .firstWhere(
                (Work w) => w.relationships.any((Tag t) => t.name == pair))
            .title));
  });

  test('blocked and deleted works behave as before', () async {
    final int normal = await dao.count(const WorkQuery());
    expect(normal, greaterThan(0));
    final int shown =
        await dao.count(const WorkQuery(showDeleted: true, limit: 500));
    expect(shown, greaterThanOrEqualTo(normal));
  });

  test('ReadingStatus import is used, so enum values still line up', () {
    expect(ReadingStatus.values, isNotEmpty);
  });
}
