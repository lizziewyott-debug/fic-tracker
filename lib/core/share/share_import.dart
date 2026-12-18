/// Reading a share file from a friend.
///
/// The file is read first and shown to me. Nothing is written until I choose a
/// mode and press Add. A work matches one of mine by its AO3 id, then by its
/// link, then by the same title and author. A value I already have is never
/// replaced, and my review and notes are never overwritten. Nothing is deleted.
library;

import '../db/dao/work_dao.dart';
import '../models/author.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../reviews/work_review.dart';
import 'share_file.dart';

/// What to do with works I already have.
enum ShareMode {
  /// Add only the works that are not in my library.
  addOnly('Add only the new works'),

  /// Add new works, and fill empty fields in works I already have.
  addAndFill('Add new works and fill empty fields');

  const ShareMode(this.label);

  final String label;
}

/// What will happen to one work in the file.
enum ShareAction { add, fill, skip }

/// One line of the preview.
class ShareCandidate {
  const ShareCandidate({
    required this.entry,
    required this.action,
    this.matchWorkId,
    this.fills = const <String>[],
    this.addsReview = false,
  });

  final ShareEntry entry;
  final ShareAction action;
  final int? matchWorkId;

  /// The plain names of the fields that will be filled.
  final List<String> fills;

  /// True when the friend's review is added because I wrote none.
  final bool addsReview;

  bool get willWrite => action != ShareAction.skip;
}

/// Everything the preview needs.
class SharePlan {
  const SharePlan({required this.candidates, required this.mode});

  final List<ShareCandidate> candidates;
  final ShareMode mode;

  int get addCount => candidates
      .where((ShareCandidate c) => c.action == ShareAction.add)
      .length;
  int get fillCount => candidates
      .where((ShareCandidate c) => c.action == ShareAction.fill)
      .length;
  int get skipCount => candidates
      .where((ShareCandidate c) => c.action == ShareAction.skip)
      .length;

  /// The same plan under the other mode, so the screen can switch at once.
  SharePlan withMode(ShareMode mode) =>
      SharePlan(candidates: candidates, mode: mode);
}

/// What happened.
class ShareReport {
  const ShareReport({
    this.added = 0,
    this.filled = 0,
    this.skipped = 0,
    this.problems = const <String>[],
  });

  final int added;
  final int filled;
  final int skipped;
  final List<String> problems;

  String get summary => '$added added, $filled filled, $skipped skipped.';
}

String _key(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

String _titleKey(String title) =>
    _key(title).replaceAll(RegExp(r'[^a-z0-9 ]'), '');

String _authorKey(String author) =>
    _key(author).replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The importer. Make one per file.
class ShareImporter {
  const ShareImporter({required WorkDao dao, this.reviews}) : _dao = dao;

  final WorkDao _dao;

  /// My own reviews, so a friend's review never replaces mine.
  final Map<int, WorkReview>? reviews;

  /// Reads the file against my library and says what each work would do.
  /// Writes nothing.
  SharePlan preview(
    ShareFile file,
    List<Work> existing, {
    ShareMode mode = ShareMode.addOnly,
  }) {
    final Map<String, Work> byAo3Id = <String, Work>{
      for (final Work work in existing)
        if (work.ao3Id != null && work.ao3Id!.isNotEmpty) work.ao3Id!: work,
    };
    final Map<String, Work> byUrl = <String, Work>{
      for (final Work work in existing)
        if (work.workUrl != null && work.workUrl!.isNotEmpty)
          work.workUrl!: work,
    };
    final Map<String, Work> byTitleAuthor = <String, Work>{
      for (final Work work in existing)
        '${_titleKey(work.title)}|${_authorKey(work.authorLine)}': work,
    };

    final List<ShareCandidate> candidates = <ShareCandidate>[];
    for (final ShareEntry entry in file.entries) {
      Work? match = entry.ao3Id == null ? null : byAo3Id[entry.ao3Id];
      match ??= entry.url == null ? null : byUrl[entry.url];
      match ??= entry.title == null
          ? null
          : byTitleAuthor[
              '${_titleKey(entry.title!)}|${_authorKey(entry.author ?? '')}'];
      if (match == null) {
        candidates.add(ShareCandidate(entry: entry, action: ShareAction.add));
        continue;
      }
      final List<String> fills = _fillsFor(entry, match);
      final bool addReview = entry.review != null &&
          !(reviews?.containsKey(match.id ?? -1) ?? false);
      if (mode == ShareMode.addOnly || (fills.isEmpty && !addReview)) {
        candidates.add(ShareCandidate(
          entry: entry,
          action: ShareAction.skip,
          matchWorkId: match.id,
          fills: fills,
          addsReview: addReview,
        ));
        continue;
      }
      candidates.add(ShareCandidate(
        entry: entry,
        action: ShareAction.fill,
        matchWorkId: match.id,
        fills: fills,
        addsReview: addReview,
      ));
    }
    return SharePlan(candidates: candidates, mode: mode);
  }

  /// The fields that would be filled, in plain words. An empty value of mine
  /// only, so nothing I wrote is replaced.
  List<String> _fillsFor(ShareEntry entry, Work work) {
    final List<String> fills = <String>[];
    if (work.summary == null || work.summary!.trim().isEmpty) {
      if (entry.summary != null) {
        fills.add('Summary');
      }
    }
    if (work.personalRating == null && entry.rating != null) {
      fills.add('My rating');
    }
    if (entry.tags.isNotEmpty && _newTags(entry, work).isNotEmpty) {
      fills.add('Tags');
    }
    if (entry.labels.isNotEmpty && _newLabels(entry, work).isNotEmpty) {
      fills.add('My labels');
    }
    return fills;
  }

  List<Tag> _newTags(ShareEntry entry, Work work) {
    final Set<String> have = <String>{
      for (final Tag tag in work.tags)
        '${tag.kind.dbValue}\u0000${_key(tag.name)}',
    };
    return <Tag>[
      for (final ShareTag tag in entry.tags)
        if (!have.contains('${tag.kind.dbValue}\u0000${_key(tag.name)}'))
          Tag(name: tag.name, kind: tag.kind, position: work.tags.length),
    ];
  }

  List<Tag> _newLabels(ShareEntry entry, Work work) {
    final Set<String> have = <String>{
      for (final Tag tag in work.customLabels) _key(tag.name),
    };
    return <Tag>[
      for (final String label in entry.labels)
        if (!have.contains(_key(label)))
          Tag(
              name: label,
              kind: TagKind.customLabel,
              position: work.tags.length),
    ];
  }

  /// Writes the plan. The screen takes a backup first.
  Future<ShareReport> apply(
    SharePlan plan,
    List<Work> existing, {
    Future<void> Function(int workId, WorkReview review)? saveReview,
  }) async {
    final Map<int, Work> byId = <int, Work>{
      for (final Work work in existing)
        if (work.id != null) work.id!: work,
    };
    int added = 0;
    int filled = 0;
    int skipped = 0;
    final List<String> problems = <String>[];

    for (final ShareCandidate candidate in plan.candidates) {
      if (!candidate.willWrite) {
        skipped++;
        continue;
      }
      final ShareEntry entry = candidate.entry;
      if (candidate.action == ShareAction.add) {
        final String title = (entry.title ?? '').trim();
        final String url = (entry.url ?? '').trim();
        if (title.isEmpty && url.isEmpty) {
          problems.add('One work in the file has no title and no link.');
          continue;
        }
        try {
          final int id = await _dao.insert(Work(
            ao3Id: entry.ao3Id,
            title: title.isEmpty ? url : title,
            importSource: WorkSources.manual,
            summary: entry.summary,
            workUrl: entry.url,
            personalRating: entry.rating,
            authors: <Author>[
              if (entry.author != null && entry.author!.trim().isNotEmpty)
                Author(name: entry.author!.trim()),
            ],
            tags: <Tag>[
              for (int i = 0; i < entry.tags.length; i++)
                Tag(
                  name: entry.tags[i].name,
                  kind: entry.tags[i].kind,
                  position: i,
                ),
              for (final String label in entry.labels)
                Tag(name: label, kind: TagKind.customLabel),
            ],
          ));
          if (entry.review != null &&
              !entry.review!.isEmpty &&
              saveReview != null) {
            await saveReview(id, entry.review!.toReview());
          }
          added++;
        } on Object catch (error) {
          problems.add('"${entry.label}" could not be added: $error');
        }
        continue;
      }

      final Work? mine = byId[candidate.matchWorkId];
      if (mine == null || mine.id == null) {
        skipped++;
        continue;
      }
      try {
        final List<Tag> tags = <Tag>[
          ...mine.tags,
          ..._newTags(entry, mine),
          ..._newLabels(entry, mine),
        ];
        final Work merged = mine.copyWith(
          summary: mine.summary == null || mine.summary!.trim().isEmpty
              ? entry.summary
              : null,
          personalRating: mine.personalRating == null ? entry.rating : null,
          authors: mine.authors.isEmpty && entry.author != null
              ? <Author>[Author(name: entry.author!.trim())]
              : null,
          tags: tags,
        );
        await _dao.update(merged);
        if (candidate.addsReview &&
            entry.review != null &&
            saveReview != null) {
          await saveReview(mine.id!, entry.review!.toReview());
        }
        filled++;
      } on Object catch (error) {
        problems.add('"${entry.label}" could not be filled: $error');
      }
    }
    return ShareReport(
      added: added,
      filled: filled,
      skipped: skipped,
      problems: problems,
    );
  }
}
