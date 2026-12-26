/// My reviews as one CSV table, ready for Excel or Google Sheets.
library;

import '../export/csv_export.dart';
import 'work_review.dart';

/// The column headings of the reviews file, in order, before the category
/// columns. Each category adds a stars column and a note column after these.
const List<String> kReviewHeaders = <String>[
  'Title',
  'Authors',
  'AO3 link',
  'My verdict',
  'My rating',
  'Read again?',
  'What I liked',
  'What did not work',
  'Review written',
];

String _date(DateTime? value) {
  if (value == null) {
    return '';
  }
  final String month = value.month.toString().padLeft(2, '0');
  final String day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}

/// Every category that needs columns: the given list plus any category id used
/// on a review that is not in the list yet.
List<ReviewCategory> _categoriesFor(
  List<ReviewEntry> entries,
  List<ReviewCategory>? categories,
) {
  final List<ReviewCategory> result = <ReviewCategory>[
    for (final ReviewCategory category
        in categories ?? kBuiltInReviewCategories)
      category,
  ];
  final Set<String> known = <String>{
    for (final ReviewCategory category in result) category.id,
  };
  for (final ReviewEntry entry in entries) {
    final Set<String> used = <String>{
      ...entry.review.ratings.keys,
      ...entry.review.notes.keys,
    };
    for (final String id in used) {
      if (known.add(id)) {
        result.add(ReviewCategory(id: id, name: reviewCategoryName(id)));
      }
    }
  }
  return result;
}

/// One row per review, newest first. The first columns follow [kReviewHeaders];
/// after them each category has a stars column and a note column.
String reviewsCsv(
  List<ReviewEntry> entries, {
  List<ReviewCategory>? categories,
}) {
  final List<ReviewCategory> columns = _categoriesFor(entries, categories);
  final List<String> headers = <String>[
    ...kReviewHeaders,
    for (final ReviewCategory category in columns) ...<String>[
      '${category.name} stars',
      '${category.name} note',
    ],
  ];
  final StringBuffer buffer = StringBuffer();
  buffer.write('\uFEFF');
  buffer.write(headers.map(csvField).join(','));
  buffer.write('\r\n');
  for (final ReviewEntry entry in entries) {
    final WorkReview review = entry.review;
    buffer.write(<String>[
      entry.work.title,
      entry.work.authorLine,
      entry.work.workUrl ?? '',
      review.verdict?.label ?? '',
      entry.work.personalRating?.toString() ?? '',
      switch (review.readAgain) {
        true => 'Yes',
        false => 'No',
        null => '',
      },
      review.liked,
      review.notWorked,
      _date(review.writtenAt),
      for (final ReviewCategory category in columns) ...<String>[
        review.ratingFor(category.id)?.toString() ?? '',
        review.noteFor(category.id),
      ],
    ].map(csvField).join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}
