/// My reviews as one CSV table, ready for Excel or Google Sheets.
library;

import '../export/csv_export.dart';
import 'work_review.dart';

/// The column headings of the reviews file, in order.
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

/// One row per review, newest first, in the same order as [kReviewHeaders].
String reviewsCsv(List<ReviewEntry> entries) {
  final StringBuffer buffer = StringBuffer();
  buffer.write('\uFEFF');
  buffer.write(kReviewHeaders.map(csvField).join(','));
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
    ].map(csvField).join(','));
    buffer.write('\r\n');
  }
  return buffer.toString();
}
