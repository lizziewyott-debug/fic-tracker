/// Finding and merging copies of the same work.
///
/// A copy can arrive twice: from my spreadsheet, from a linked file and from
/// AO3. Merging keeps every note line and the newest reading place. Merging
/// removes the extra row in my library only. No bookmark is deleted on AO3,
/// and the extra copy's bookmark is left exactly as it is there.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/enums.dart';
import '../models/work.dart';

/// Why two works look like the same story.
enum DuplicateReason {
  sameAo3Id('The same AO3 id'),
  sameUrl('The same AO3 link'),
  sameTitleAndAuthor('The same title and an author in common');

  const DuplicateReason(this.label);

  final String label;
}

/// Works that look like copies, and why.
class DuplicateGroup {
  const DuplicateGroup({required this.works, required this.reason});

  final List<Work> works;
  final DuplicateReason reason;

  String get title => works.first.title;
}

/// Finds likely copies. Each work appears in at most one group.
List<DuplicateGroup> findDuplicates(List<Work> works) {
  final Set<int> used = <int>{};
  final List<DuplicateGroup> groups = <DuplicateGroup>[];

  for (final DuplicateReason reason in DuplicateReason.values) {
    final Map<String, List<Work>> buckets = <String, List<Work>>{};
    for (final Work work in works) {
      if (work.id == null || used.contains(work.id)) {
        continue;
      }
      final String? key = _keyFor(work, reason);
      if (key == null || key.isEmpty) {
        continue;
      }
      buckets.putIfAbsent(key, () => <Work>[]).add(work);
    }
    for (final List<Work> bucket in buckets.values) {
      if (bucket.length < 2) {
        continue;
      }
      final List<Work> fresh = bucket
          .where((Work work) => !used.contains(work.id))
          .toList(growable: false);
      if (fresh.length < 2) {
        continue;
      }
      used.addAll(fresh.map((Work work) => work.id!));
      groups.add(DuplicateGroup(works: fresh, reason: reason));
    }
  }
  return groups;
}

String? _keyFor(Work work, DuplicateReason reason) {
  switch (reason) {
    case DuplicateReason.sameAo3Id:
      final String id = (work.ao3Id ?? '').trim();
      return id.isEmpty ? null : 'ao3:$id';
    case DuplicateReason.sameUrl:
      final String url = (work.workUrl ?? '').trim().toLowerCase();
      if (url.isEmpty) {
        return null;
      }
      return 'url:${url.replaceAll(RegExp(r'/+$'), '')}';
    case DuplicateReason.sameTitleAndAuthor:
      final String title = _titleKey(work.title);
      if (title.isEmpty || work.authors.isEmpty) {
        return null;
      }
      final List<String> authors = work.authors
          .map((dynamic author) => _nameKey(author.name as String))
          .where((String name) => name.isNotEmpty)
          .toList(growable: false);
      if (authors.isEmpty) {
        return null;
      }
      // The key is the title plus the first author in order, so two copies
      // with the same title and one shared author land in the same bucket.
      authors.sort();
      return 'title:$title|author:${authors.first}';
  }
}

/// A title with no punctuation, no case and single spaces, for comparing.
String _titleKey(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _nameKey(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// Joins the notes of every copy, and never loses a line.
///
/// A block that appears in more than one copy is kept once.
String mergeNotes(List<Work> copies) {
  final List<String> blocks = <String>[];
  for (final Work work in copies) {
    final String text = (work.notes ?? '').trim();
    if (text.isEmpty) {
      continue;
    }
    for (final String block in text.split(RegExp(r'\n\s*\n'))) {
      final String clean = block.trim();
      if (clean.isEmpty) {
        continue;
      }
      final String key = clean.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final bool known = blocks.any((String kept) =>
          kept.toLowerCase().replaceAll(RegExp(r'\s+'), ' ') == key);
      if (!known) {
        blocks.add(clean);
      }
    }
  }
  return blocks.join('\n\n');
}

/// The copy whose reading place is newest.
///
/// "Newest" means the last time the entry changed, then the start date, then
/// the chapter. A copy with no dates still counts when it is the only one with
/// a reading place.
Work newestReadingPlace(List<Work> copies) {
  Work best = copies.first;
  for (final Work work in copies.skip(1)) {
    if (_compareReading(work, best) > 0) {
      best = work;
    }
  }
  return best;
}

/// A copy that opened the story beats one that never did. Between two copies
/// that both opened it, the one changed last wins.
int _compareReading(Work a, Work b) {
  final int started = _started(a).compareTo(_started(b));
  if (started != 0) {
    return started;
  }
  return _changedAt(a).compareTo(_changedAt(b));
}

int _started(Work work) {
  final bool opened = (work.currentChapter ?? 0) > 0 ||
      work.readingStatus == ReadingStatus.reading ||
      work.readingStatus == ReadingStatus.read ||
      work.readingStatus == ReadingStatus.rereading;
  return opened ? 1 : 0;
}

int _changedAt(Work work) {
  return work.updatedAt?.millisecondsSinceEpoch ??
      work.dateStarted?.millisecondsSinceEpoch ??
      work.createdAt?.millisecondsSinceEpoch ??
      0;
}

/// The collections of every copy, each name once, as one line like AO3's own.
String? mergeCollections(List<Work> copies) {
  final List<String> names = <String>[];
  for (final Work work in copies) {
    final String text = (work.bookmarkCollections ?? '').trim();
    if (text.isEmpty) {
      continue;
    }
    for (final String name in text.split(',')) {
      final String clean = name.trim();
      if (clean.isEmpty) {
        continue;
      }
      final bool known = names.any(
        (String kept) => kept.toLowerCase() == clean.toLowerCase(),
      );
      if (!known) {
        names.add(clean);
      }
    }
  }
  return names.isEmpty ? null : names.join(', ');
}

/// The work to keep, with the details of every copy folded into it.
Work mergeWorkDetails(List<Work> copies, {required Work keep}) {
  final Work place = newestReadingPlace(copies);
  final String notes = mergeNotes(copies);
  final String? collections = mergeCollections(copies);
  return keep.copyWith(
    notes: notes.isEmpty ? keep.notes : notes,
    bookmarkCollections: collections ?? keep.bookmarkCollections,
    currentChapter: place.currentChapter ?? keep.currentChapter,
    readingStatus: place.readingStatus,
    dateStarted: place.dateStarted ?? keep.dateStarted,
    dateFinished: place.dateFinished ?? keep.dateFinished,
    timesRead: copies
        .map((Work work) => work.timesRead)
        .fold<int>(0, (int a, int b) => a > b ? a : b),
    isFavorite: copies.any((Work work) => work.isFavorite) || keep.isFavorite,
    priority: place.priority != Priority.none ? place.priority : keep.priority,
  );
}

/// Merges copies in the library: one row stays, the others go.
class DuplicateMerger {
  DuplicateMerger.fromAppDatabase(AppDatabase app) : _app = app;

  final AppDatabase _app;

  /// Folds [others] into [keep] and removes their rows.
  ///
  /// Runs in one transaction. If anything fails, nothing changes. Shelf
  /// membership moves to the kept work first, so no shelf loses the story.
  /// Returns how many rows were removed.
  Future<int> merge(Work keep, List<Work> others) async {
    final int? keepId = keep.id;
    if (keepId == null) {
      throw const FormatException('The work to keep has no id.');
    }
    final List<Work> copies = <Work>[keep, ...others];
    final Work merged = mergeWorkDetails(copies, keep: keep);

    await _app.db.transaction((Transaction txn) async {
      for (final Work other in others) {
        if (other.id == null || other.id == keepId) {
          continue;
        }
        // Move every shelf row first: "INSERT OR IGNORE" keeps the kept
        // work's own place on a shelf it is already on.
        await txn.rawInsert(
          'INSERT OR IGNORE INTO shelf_works(shelf_id, work_id, position, added_at) '
          'SELECT shelf_id, ?, position, added_at FROM shelf_works '
          'WHERE work_id = ?',
          <Object?>[keepId, other.id],
        );
        // The tags and authors of a copy join the kept work too, so a merge
        // never loses a tag that only one copy had.
        await txn.rawInsert(
          'INSERT OR IGNORE INTO work_tags(work_id, tag_id, position) '
          'SELECT ?, tag_id, position FROM work_tags WHERE work_id = ?',
          <Object?>[keepId, other.id],
        );
        await txn.rawInsert(
          'INSERT OR IGNORE INTO work_authors(work_id, author_id, position) '
          'SELECT ?, author_id, position FROM work_authors WHERE work_id = ?',
          <Object?>[keepId, other.id],
        );
        await txn.delete(
          'works',
          where: 'id = ?',
          whereArgs: <Object?>[other.id],
        );
      }
      final Map<String, Object?> fields = merged.toMap()..remove('id');
      await txn.update(
        'works',
        fields,
        where: 'id = ?',
        whereArgs: <Object?>[keepId],
      );
    });
    return others.where((Work work) => work.id != null).length;
  }
}
