/// One table of every work and its fields, shared by the CSV and Excel
/// exports so the two always carry the same columns.
library;

import '../format/display.dart';
import '../models/enums.dart';
import '../models/tag.dart';
import '../models/work.dart';
import '../reviews/work_review.dart';

/// One cell. A cell holds text or a number; the writer picks the right type.
class ExportCell {
  const ExportCell.text(this.text) : number = null;
  const ExportCell.number(num this.number) : text = null;

  final String? text;
  final num? number;

  bool get isBlank => number == null && (text == null || text!.isEmpty);
}

/// The column headings, in order.
const List<String> kExportHeaders = <String>[
  'Title',
  'Authors',
  'AO3 link',
  'AO3 id',
  'Fandom',
  'Relationships',
  'Characters',
  'Additional tags',
  'Warnings',
  'Rating',
  'My bookmark tags',
  'AO3 bookmark note',
  'Bookmarked on',
  'Private bookmark',
  'Recommended',
  'My labels',
  'Mood tags',
  'Trope tags',
  'Summary',
  'Series',
  'Part',
  'Reading status',
  'Work status',
  'Words',
  'Chapters posted',
  'Chapters total',
  'My rating',
  'Priority',
  'Current chapter',
  'Times read',
  'Date added',
  'Date started',
  'Date finished',
  'Last read',
  'Updated on AO3',
  'Last synced',
  'Notes',
  'Why I dropped it',
  'Recommended by',
  'Collections',
  'Downloaded',
  'Download format',
  'Deleted on AO3',
  'Hidden in my library',
  'Favourite',
  'My verdict',
  'Read again?',
  'What I liked',
  'What did not work',
  'Review written',
  'Category ratings',
  'Category notes',
];

String _names(Iterable<Tag> tags) => tags.map((Tag t) => t.name).join(' | ');

List<Tag> _ofKind(Work work, TagKind kind) =>
    work.tags.where((Tag tag) => tag.kind == kind).toList();

/// One row per work, in the same order as [kExportHeaders].
///
/// [reviews] adds my own review of a work to its row. A work with no review
/// leaves those cells blank. [categories] gives the names for the category
/// rating and note columns.
List<List<ExportCell>> exportRows(
  List<Work> works, {
  Map<int, WorkReview> reviews = const <int, WorkReview>{},
  List<ReviewCategory> categories = kBuiltInReviewCategories,
}) {
  String ratingText(WorkReview? review) {
    if (review == null || review.ratings.isEmpty) {
      return '';
    }
    return review.ratings.entries
        .map((MapEntry<String, int> entry) =>
            '${reviewCategoryName(entry.key, categories)}: ${entry.value}/5')
        .join(' | ');
  }

  String noteText(WorkReview? review) {
    if (review == null || review.notes.isEmpty) {
      return '';
    }
    return review.notes.entries
        .where(
            (MapEntry<String, String> entry) => entry.value.trim().isNotEmpty)
        .map((MapEntry<String, String> entry) =>
            '${reviewCategoryName(entry.key, categories)}: ${entry.value.trim().replaceAll('\n', ' ')}')
        .join(' | ');
  }

  return <List<ExportCell>>[
    for (final Work work in works)
      <ExportCell>[
        ExportCell.text(work.title),
        ExportCell.text(work.authors.map((a) => a.name).join(' | ')),
        ExportCell.text(work.workUrl ?? ''),
        ExportCell.text(work.ao3Id ?? ''),
        ExportCell.text(_names(work.fandoms)),
        ExportCell.text(_names(work.relationships)),
        ExportCell.text(_names(_ofKind(work, TagKind.character))),
        ExportCell.text(_names(_ofKind(work, TagKind.freeform))),
        ExportCell.text(_names(_ofKind(work, TagKind.warning))),
        ExportCell.text(work.rating ?? ''),
        ExportCell.text(_names(work.bookmarkTags)),
        ExportCell.text(work.bookmarkNotes ?? ''),
        ExportCell.text(formatDayIso(work.bookmarkedAt)),
        ExportCell.text(work.bookmarkPrivate ? 'Yes' : 'No'),
        ExportCell.text(work.bookmarkRec ? 'Yes' : 'No'),
        ExportCell.text(_names(work.customLabels)),
        ExportCell.text(_names(_ofKind(work, TagKind.mood))),
        ExportCell.text(_names(_ofKind(work, TagKind.trope))),
        ExportCell.text(work.summary ?? ''),
        ExportCell.text(work.seriesName ?? ''),
        if (work.seriesPosition == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.seriesPosition!),
        ExportCell.text(work.readingStatus.label),
        ExportCell.text(work.workStatus.label),
        if (work.wordCount == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.wordCount!),
        if (work.chaptersPosted == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.chaptersPosted!),
        if (work.chaptersTotal == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.chaptersTotal!),
        if (work.personalRating == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.personalRating!),
        ExportCell.text(work.priority.label),
        if (work.currentChapter == null)
          const ExportCell.text('')
        else
          ExportCell.number(work.currentChapter!),
        ExportCell.number(work.timesRead),
        ExportCell.text(formatDayIso(work.createdAt)),
        ExportCell.text(formatDayIso(work.dateStarted)),
        ExportCell.text(formatDayIso(work.dateFinished)),
        ExportCell.text(formatDayIso(work.updatedAt)),
        ExportCell.text(formatDayIso(work.lastUpdated)),
        ExportCell.text(formatDayIso(work.lastSyncedAt)),
        ExportCell.text(work.notes ?? ''),
        ExportCell.text(work.dropReason ?? ''),
        ExportCell.text(work.recommendedBy ?? ''),
        ExportCell.text(work.bookmarkCollections ?? ''),
        ExportCell.text(work.isDownloaded ? 'Yes' : 'No'),
        ExportCell.text(work.downloadFormat?.label ?? ''),
        ExportCell.text(work.isDeletedOnAo3 ? 'Yes' : 'No'),
        ExportCell.text(work.isHidden ? 'Yes' : 'No'),
        ExportCell.text(work.isFavorite ? 'Yes' : 'No'),
        ExportCell.text(
            work.id == null ? '' : (reviews[work.id]?.verdict?.label ?? '')),
        ExportCell.text(
            switch (work.id == null ? null : reviews[work.id]?.readAgain) {
          true => 'Yes',
          false => 'No',
          null => '',
        }),
        ExportCell.text(work.id == null ? '' : (reviews[work.id]?.liked ?? '')),
        ExportCell.text(
            work.id == null ? '' : (reviews[work.id]?.notWorked ?? '')),
        ExportCell.text(
            formatDayIso(work.id == null ? null : reviews[work.id]?.writtenAt)),
        ExportCell.text(work.id == null ? '' : ratingText(reviews[work.id])),
        ExportCell.text(work.id == null ? '' : noteText(reviews[work.id])),
      ],
  ];
}
