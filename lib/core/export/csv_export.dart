/// CSV export of the whole library, ready for Excel or Google Sheets.
library;

import 'dart:convert';
import 'dart:io';

import '../models/work.dart';
import '../reviews/work_review.dart';
import 'export_rows.dart';

/// One field, quoted the way RFC 4180 asks.
String csvField(String value) {
  final bool needsQuotes = value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r');
  final String escaped = value.replaceAll('"', '""');
  return needsQuotes ? '"$escaped"' : escaped;
}

/// The whole table as CSV text.
///
/// The text starts with a byte order mark so Excel reads the letters correctly,
/// and lines end with CRLF, which every spreadsheet accepts.
String csvFor(
  List<Work> works, {
  Map<int, WorkReview> reviews = const <int, WorkReview>{},
  List<ReviewCategory> categories = kBuiltInReviewCategories,
}) {
  final StringBuffer buffer = StringBuffer();
  buffer.write('\uFEFF');
  buffer.write(kExportHeaders.map(csvField).join(','));
  buffer.write('\r\n');
  for (final List<ExportCell> row
      in exportRows(works, reviews: reviews, categories: categories)) {
    buffer.write(
      row
          .map((ExportCell cell) =>
              csvField(cell.number?.toString() ?? cell.text ?? ''))
          .join(','),
    );
    buffer.write('\r\n');
  }
  return buffer.toString();
}

/// Writes the CSV beside the chosen folder and returns the file.
Future<File> writeCsvFile(
  String folder,
  String fileName,
  List<Work> works,
) async {
  final File file = File('$folder${Platform.pathSeparator}$fileName');
  await file.writeAsBytes(utf8.encode(csvFor(works)), flush: true);
  return file;
}
