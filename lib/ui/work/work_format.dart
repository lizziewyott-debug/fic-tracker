/// Small formatting helpers for the work screens.
///
/// Plain text only: no locale packages, so the same words appear on Windows,
/// phone and tablet.
library;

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
    return 'Unknown';
  }
  return '${formatNumber(words)} words';
}

const List<String> _months = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// For example "9 Dec 2026".
String formatDate(DateTime? date) {
  if (date == null) {
    return '-';
  }
  final DateTime local = date.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

/// For example "9 Dec 2026, 14:05".
String formatDateTime(DateTime? date) {
  if (date == null) {
    return '-';
  }
  final DateTime local = date.toLocal();
  final String hour = local.hour.toString().padLeft(2, '0');
  final String minute = local.minute.toString().padLeft(2, '0');
  return '${formatDate(local)}, $hour:$minute';
}

/// "Chapter 3 of 12", or a short answer when the numbers are missing.
String formatChapterProgress(int? current, int? posted, int? total) {
  if (posted == null && total == null) {
    return 'No chapter count';
  }
  final String of = total == null || total == 0 ? '$posted' : '$posted/$total';
  return 'Chapter ${current ?? 0} of $of posted';
}

/// AO3's five ratings, in AO3 order.
const List<String> kAo3Ratings = <String>[
  'Not Rated',
  'General Audiences',
  'Teen And Up Audiences',
  'Mature',
  'Explicit',
];
