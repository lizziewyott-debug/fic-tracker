/// One chosen library column turned into words for a row or a card.
library;

import 'package:intl/intl.dart';

import '../../core/library/library_columns.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';

/// The text for [column] on [work]. A custom column reads from [customValues].
String columnText(
  Work work,
  LibraryColumn column,
  Map<String, String> customValues,
) {
  switch (column.key) {
    case 'title':
      return work.title;
    case 'author':
      return work.authorLine;
    case 'fandom':
      return work.fandoms.map((_) => '').isEmpty
          ? ''
          : work.fandoms.map((dynamic tag) => tag.name as String).join(', ');
    case 'relationship':
      return work.relationships
          .map((dynamic tag) => tag.name as String)
          .join(', ');
    case 'status':
      return work.readingStatus.label;
    case 'workStatus':
      return work.workStatus.label;
    case 'words':
      return work.wordCount == null
          ? ''
          : NumberFormat.decimalPattern().format(work.wordCount);
    case 'rating':
      return work.personalRating == null ? '' : '${work.personalRating}/5';
    case 'priority':
      return work.priority == Priority.none ? '' : work.priority.label;
    case 'added':
      return work.createdAt == null
          ? ''
          : DateFormat.yMMMd().format(work.createdAt!);
    case 'updated':
      return work.lastUpdated == null
          ? ''
          : DateFormat.yMMMd().format(work.lastUpdated!);
    default:
      return customValues[column.label] ?? '';
  }
}

/// The columns to show under a row or a card, with a value. Empty ones are left
/// out so the list stays quiet.
List<(String, String)> extraColumnPairs(
  Work work,
  List<LibraryColumn> columns,
  Map<String, String> customValues,
) {
  return <(String, String)>[
    for (final LibraryColumn column in columns)
      if (columnText(work, column, customValues).trim().isNotEmpty)
        (column.label, columnText(work, column, customValues)),
  ];
}
