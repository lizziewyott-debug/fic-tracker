/// The merge rules for two devices.
///
/// The rule from MASTER_PROMPT.md: merge, never replace. A work is matched by
/// its permanent id, then by its AO3 id. For each field the app knows three
/// values: what the two devices agreed on last time, what this device has now,
/// and what the other device has now.
///
/// - Same value on both: keep it.
/// - Only one changed: take the changed one.
/// - Both changed: let the newer change win, and remember it as a conflict so
///   the screen can ask me which words I want when it is text.
///
/// A field I corrected by hand on this device stays mine.
library;

import 'dart:convert';

import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import 'sync_file.dart';

/// One field that changed on both devices, with both values.
class FieldConflict {
  const FieldConflict({
    required this.field,
    required this.label,
    required this.mine,
    required this.theirs,
  });

  final String field;
  final String label;
  final Object? mine;
  final Object? theirs;

  /// Both values in words, for the screen.
  String get mineText => _show(mine);
  String get theirsText => _show(theirs);

  static String _show(Object? value) {
    if (value == null || '$value'.trim().isEmpty) {
      return '(empty)';
    }
    return '$value';
  }
}

/// The result for one work.
class WorkMerge {
  WorkMerge({
    required this.syncId,
    required this.isNew,
    required this.map,
    required this.tags,
    required this.authors,
    required this.local,
    required this.conflicts,
  });

  final String syncId;
  final bool isNew;

  /// The merged fields, ready to become a work row.
  final Map<String, Object?> map;

  final List<Tag> tags;
  final List<Author> authors;

  /// The work as this device has it now, when it has one.
  final Work? local;

  final List<FieldConflict> conflicts;

  /// Builds the work that will be saved.
  Work build() {
    final Work merged = Work.fromMap(map, authors: authors, tags: tags);
    final Work? existing = local;
    if (existing == null) {
      return merged;
    }
    // A work keeps its row id and its device folder path. Those never travel.
    return merged.copyWith(
      id: existing.id,
      syncId: syncId,
      filePath: existing.filePath,
      isDownloaded: existing.isDownloaded,
      downloadFormat: existing.downloadFormat,
      downloadedAt: existing.downloadedAt,
    );
  }

  /// The same merge, but every conflicting text field keeps my words.
  Work buildKeepingMine() {
    final Map<String, Object?> patched = <String, Object?>{...map};
    for (final FieldConflict conflict in conflicts) {
      if (conflict.field == 'bookmark_tags') {
        continue;
      }
      patched[conflict.field] = conflict.mine;
    }
    final Work merged =
        Work.fromMap(patched, authors: authors, tags: _tagsKeepingMine())
            .copyWith(
      id: local?.id,
      syncId: syncId,
      filePath: local?.filePath,
      isDownloaded: local?.isDownloaded,
      downloadFormat: local?.downloadFormat,
      downloadedAt: local?.downloadedAt,
    );
    return merged;
  }

  /// Bookmark tags are a list, so they are kept from my local work directly.
  List<Tag> _tagsKeepingMine() {
    final Work? existing = local;
    if (existing == null ||
        !conflicts.any((FieldConflict c) => c.field == 'bookmark_tags')) {
      return tags;
    }
    final List<Tag> all = <Tag>[
      ...tags.where((Tag tag) => tag.kind != TagKind.bookmark),
      ...existing.bookmarkTags,
    ];
    return <Tag>[
      for (int i = 0; i < all.length; i++) all[i].copyWith(position: i),
    ];
  }
}

/// What the file should remember as agreed, so the next merge can tell who
/// changed what.
class SyncBase {
  const SyncBase({required this.syncId, required this.json, required this.at});

  final String syncId;
  final String json;
  final DateTime at;
}

class SyncMerger {
  const SyncMerger();

  /// Fields where both devices changing them is worth a question.
  static const Set<String> textFields = <String>{
    'title',
    'summary',
    'notes',
    'drop_reason',
    'dropped_at_chapter',
    'recommended_by',
    'series_name',
    'language',
    'bookmark_collections',
    'bookmark_notes',
    'bookmark_tags',
  };

  /// Fields the merge compares. Everything else stays as this device has it.
  static const List<String> mergedFields = <String>[
    'ao3_id',
    'title',
    'summary',
    'work_url',
    'rating',
    'language',
    'word_count',
    'chapters_posted',
    'chapters_total',
    'work_status',
    'last_updated',
    'is_external',
    'is_deleted_on_ao3',
    'is_hidden',
    'hidden_at',
    'series_name',
    'series_url',
    'series_position',
    'ao3_series_id',
    'reading_status',
    'is_favorite',
    'current_chapter',
    'personal_rating',
    'date_started',
    'date_finished',
    'times_read',
    'notes',
    'drop_reason',
    'dropped_at_chapter',
    'tbr_priority',
    'recommended_by',
    'bookmark_id',
    'bookmark_private',
    'bookmark_rec',
    'bookmark_collections',
    'bookmark_notes',
    'bookmark_created_at',
    'bookmark_tags_ao3',
    'bookmark_notes_ao3',
    'is_marked_for_later',
    'ao3_fetched_at',
    'local_overrides',
    'import_source',
    'import_batch_id',
    'import_batch_at',
    'user_edited_at',
    'sample_removed',
  ];

  static const Map<String, String> labels = <String, String>{
    'title': 'Title',
    'summary': 'Summary',
    'notes': 'My notes',
    'drop_reason': 'Why I stopped',
    'dropped_at_chapter': 'Where I stopped',
    'recommended_by': 'Recommended by',
    'series_name': 'Series',
    'language': 'Language',
    'bookmark_collections': 'Collections',
    'bookmark_notes': 'AO3 bookmark note',
    'bookmark_tags': 'Bookmark tags',
  };

  /// Merges one work. [base] is what the two devices agreed on last time, when
  /// this app knows it.
  WorkMerge merge({
    required SyncWork theirs,
    Work? mine,
    SyncWork? base,
  }) {
    final Map<String, Object?> theirsMap = theirs.map;
    final Map<String, Object?>? baseMap = base?.map;
    final Map<String, Object?> mineMap =
        mine == null ? <String, Object?>{} : mine.toMap();
    final Set<String> overrides = mine?.localOverrides ?? const <String>{};
    final int mineAt = _int(mineMap['updated_at']);
    final int theirsAt = _int(theirsMap['updated_at']);

    final Map<String, Object?> merged = <String, Object?>{
      if (mine != null) ...mineMap,
      if (mine == null) ...theirsMap,
    };
    final List<FieldConflict> conflicts = <FieldConflict>[];

    for (final String field in mergedFields) {
      // An older sync file has no value for a new column. Keep what I have.
      if (mine != null && !theirsMap.containsKey(field)) {
        merged[field] = mineMap[field];
        continue;
      }
      // A field I corrected by hand is mine, whatever the other device says.
      if (overrides.contains(field)) {
        merged[field] = mineMap[field];
        continue;
      }
      final Object? mineValue = mineMap[field];
      final Object? theirsValue = theirsMap[field];
      if (_same(mineValue, theirsValue)) {
        merged[field] = mineValue;
        continue;
      }
      if (baseMap != null && _same(mineValue, baseMap[field])) {
        merged[field] = theirsValue;
        continue;
      }
      if (baseMap != null && _same(theirsValue, baseMap[field])) {
        merged[field] = mineValue;
        continue;
      }
      // Both devices changed this field, or there is no agreed base yet.
      // The newer change wins, and text is listed so I can choose.
      final bool newestMine = mineAt >= theirsAt;
      merged[field] = newestMine ? mineValue : theirsValue;
      if (textFields.contains(field)) {
        conflicts.add(FieldConflict(
          field: field,
          label: labels[field] ?? field,
          mine: mineValue,
          theirs: theirsValue,
        ));
      }
    }

    merged['sync_id'] = theirs.syncId;
    merged['updated_at'] = mineAt > theirsAt ? mineAt : theirsAt;

    final List<String> mineNames = _names(mine?.bookmarkTags ?? const <Tag>[]);
    final List<String> theirsNames = _names(
        theirs.tags.where((Tag tag) => tag.kind == TagKind.bookmark).toList());
    final List<String> baseNames = base == null
        ? const <String>[]
        : _names(base.tags
            .where((Tag tag) => tag.kind == TagKind.bookmark)
            .toList());
    final _NameMerge bookmarkTags = _mergeNames(
      mine: mineNames,
      theirs: theirsNames,
      base: base == null ? null : baseNames,
      newestMine: mineAt >= theirsAt,
    );
    if (bookmarkTags.conflict) {
      conflicts.add(FieldConflict(
        field: 'bookmark_tags',
        label: labels['bookmark_tags'] ?? 'Bookmark tags',
        mine: mineNames.join(', '),
        theirs: theirsNames.join(', '),
      ));
    }

    final List<String> mineLabels = _names(mine?.customLabels ?? const <Tag>[]);
    final List<String> theirsLabels = _names(theirs.tags
        .where((Tag tag) => tag.kind == TagKind.customLabel)
        .toList());
    final List<String> baseLabels = base == null
        ? const <String>[]
        : _names(base.tags
            .where((Tag tag) => tag.kind == TagKind.customLabel)
            .toList());
    final _NameMerge labelsMerged = _mergeNames(
      mine: mineLabels,
      theirs: theirsLabels,
      base: base == null ? null : baseLabels,
      newestMine: mineAt >= theirsAt,
    );

    // AO3's own tags and the authors come from whichever side is newer, so a
    // work I have never synced still gets its real tags.
    final bool useTheirs = mine == null || theirsAt > mineAt;
    final List<Tag> workTags = <Tag>[
      ...(useTheirs
              ? theirs.tags.where((Tag tag) => tag.kind.isWorkTag)
              : mine.tags.where((Tag tag) => tag.kind.isWorkTag))
          .map((Tag tag) =>
              Tag(name: tag.name, kind: tag.kind, position: tag.position)),
    ];
    final List<Author> authors = useTheirs ? theirs.authors : mine.authors;

    final List<Tag> tags = <Tag>[];
    int next = 0;
    for (final Tag tag in workTags) {
      tags.add(Tag(name: tag.name, kind: tag.kind, position: next));
      next++;
    }
    for (final String name in bookmarkTags.names) {
      tags.add(Tag(name: name, kind: TagKind.bookmark, position: next));
      next++;
    }
    for (final String name in labelsMerged.names) {
      tags.add(Tag(name: name, kind: TagKind.customLabel, position: next));
      next++;
    }

    return WorkMerge(
      syncId: theirs.syncId,
      isNew: mine == null,
      map: merged,
      tags: tags,
      authors: authors,
      local: mine,
      conflicts: conflicts,
    );
  }

  /// The state to remember as agreed after this merge.
  SyncBase baseFor(WorkMerge merge, Work saved) {
    final SyncWork asFile = SyncWork(
      syncId: merge.syncId,
      map: saved.toMap(),
      tags: saved.tags,
      authors: saved.authors,
    );
    return SyncBase(
      syncId: merge.syncId,
      json: jsonEncode(asFile.toJson()),
      at: DateTime.now(),
    );
  }

  static List<String> _names(List<Tag> tags) =>
      <String>[for (final Tag tag in tags) tag.name];

  /// Three-way merge for a list of tag names. The order of the chosen side is
  /// kept, because AO3 shows bookmark tags in the order I put them.
  static _NameMerge _mergeNames({
    required List<String> mine,
    required List<String> theirs,
    required List<String>? base,
    required bool newestMine,
  }) {
    if (_sameList(mine, theirs)) {
      return _NameMerge(mine, false);
    }
    if (base != null && _sameList(mine, base)) {
      return _NameMerge(theirs, false);
    }
    if (base != null && _sameList(theirs, base)) {
      return _NameMerge(mine, false);
    }
    return _NameMerge(newestMine ? mine : theirs, true);
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i].toLowerCase() != b[i].toLowerCase()) {
        return false;
      }
    }
    return true;
  }

  static bool _same(Object? a, Object? b) {
    if (a == b) {
      return true;
    }
    // A value that went through JSON may come back as another number type.
    return jsonEncode(a) == jsonEncode(b);
  }

  static int _int(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return 0;
  }
}

class _NameMerge {
  const _NameMerge(this.names, this.conflict);

  final List<String> names;
  final bool conflict;
}
