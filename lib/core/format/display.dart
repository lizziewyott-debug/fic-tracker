/// The one place that turns numbers, dates and ratings into words, so the
/// library columns, the CSV and the Excel file all say the same thing.
library;

import 'package:intl/intl.dart';

/// A count with thousands marks, for example 12,480. An empty value is blank.
String formatCount(int? value) {
  return value == null ? '' : NumberFormat.decimalPattern().format(value);
}

/// A day as 2026-12-11, used by the CSV and Excel exports.
String formatDayIso(DateTime? value) {
  if (value == null) {
    return '';
  }
  final String month = value.month.toString().padLeft(2, '0');
  final String day = value.day.toString().padLeft(2, '0');
  return '${value.year}-$month-$day';
}

/// A day as Dec 11, 2026, used by the library columns.
String formatDayShort(DateTime? value) {
  return value == null ? '' : DateFormat.yMMMd().format(value);
}

/// My rating out of five, for example 4/5. An empty rating is blank.
String formatRating(int? value) {
  return value == null ? '' : '$value/5';
}
