/// Small formatting helpers for the work screens.
///
/// Plain text only: no locale packages, so the same words appear on Windows,
/// phone and tablet.
library;

import '../../core/i18n/strings.dart';

String formatNumber(int? value) {
  if (value == null) {
    return '-';
  }
  final String digits = value.abs().toString();
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

String formatWordCount(int? words) {
  if (words == null) {
    return tr('screen.work.work.detail.screen.unknown');
  }
  return tr('screen.reader.reader.screen.value1_words',
      <String, String>{'value1': formatNumber(words)});
}

final List<String> _months = <String>[
  tr('screen.work.work.format.jan'),
  tr('screen.work.work.format.feb'),
  tr('screen.work.work.format.mar'),
  tr('screen.work.work.format.apr'),
  tr('screen.looking.looking.back.screen.may'),
  tr('screen.work.work.format.jun'),
  tr('screen.work.work.format.jul'),
  tr('screen.work.work.format.aug'),
  tr('screen.work.work.format.sep'),
  tr('screen.work.work.format.oct'),
  tr('screen.work.work.format.nov'),
  tr('screen.work.work.format.dec'),
];

/// For example "9 Dec 2026".
String formatDate(DateTime? date) {
  if (date == null) {
    return '-';
  }
  final DateTime local = date.toLocal();
  return tr('screen.work.work.format.value1_value2_value3', <String, String>{
    'value1': '${local.day}',
    'value2': _months[local.month - 1],
    'value3': '${local.year}'
  });
}

/// For example "9 Dec 2026, 14:05".
String formatDateTime(DateTime? date) {
  if (date == null) {
    return '-';
  }
  final DateTime local = date.toLocal();
  final String hour = local.hour.toString().padLeft(2, '0');
  final String minute = local.minute.toString().padLeft(2, '0');
  return tr('screen.work.work.format.value1_value2_value3_14', <String, String>{
    'value1': formatDate(local),
    'value2': hour,
    'value3': minute
  });
}

/// "Chapter 3 of 12", or a short answer when the numbers are missing.
String formatChapterProgress(int? current, int? posted, int? total) {
  if (posted == null && total == null) {
    return tr('screen.work.work.format.no_chapter_count');
  }
  final String of = total == null || total == 0 ? '$posted' : '$posted/$total';
  return tr('screen.work.work.format.chapter_value1_of_value2_posted',
      <String, String>{'value1': '${current ?? 0}', 'value2': of});
}

/// AO3's five ratings, in AO3 order.
final List<String> kAo3Ratings = <String>[
  tr('screen.work.work.format.not_rated'),
  tr('screen.work.work.format.general_audiences'),
  tr('screen.work.work.format.teen_and_up_audiences'),
  tr('screen.work.work.format.mature'),
  tr('screen.work.work.format.explicit'),
];
