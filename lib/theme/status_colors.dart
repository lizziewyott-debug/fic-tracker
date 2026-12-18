/// Colour-coded statuses, priorities and ratings.
///
/// Rules from MASTER_PROMPT.md: the colours match the theme, are easy to tell
/// apart, and always appear with a text label (the label is the screen's job,
/// not this file's). Every reading-status colour keeps black or white text at
/// 4.5:1 or better, so the label stays readable on top of it.
library;

import 'dart:ui' show Color;

import '../core/models/enums.dart';
import 'palettes.dart';

class StatusColors {
  const StatusColors({
    required this.unread,
    required this.toBeRead,
    required this.reading,
    required this.read,
    required this.rereading,
    required this.onHold,
    required this.dropped,
    required this.pending,
    required this.priorityHigh,
    required this.priorityMedium,
    required this.priorityLow,
    required this.ratingLow,
    required this.ratingMid,
    required this.ratingHigh,
    this.neutral = const Color(0xFF796E73),
  });

  final Color unread;
  final Color toBeRead;
  final Color reading;
  final Color read;
  final Color rereading;
  final Color onHold;
  final Color dropped;
  final Color pending;

  final Color priorityHigh;
  final Color priorityMedium;
  final Color priorityLow;

  final Color ratingLow;
  final Color ratingMid;
  final Color ratingHigh;

  /// Used for "no priority", "no rating" and other empty values.
  final Color neutral;

  Color forReadingStatus(ReadingStatus status) {
    switch (status) {
      case ReadingStatus.unread:
        return unread;
      case ReadingStatus.toBeRead:
        return toBeRead;
      case ReadingStatus.reading:
        return reading;
      case ReadingStatus.read:
        return read;
      case ReadingStatus.rereading:
        return rereading;
      case ReadingStatus.onHold:
        return onHold;
      case ReadingStatus.dropped:
        return dropped;
      case ReadingStatus.pending:
        return pending;
    }
  }

  /// Black or white, whichever reads better on [background].
  Color textOn(Color background) {
    final double black = contrastRatio(const Color(0xFF000000), background);
    final double white = contrastRatio(const Color(0xFFFFFFFF), background);
    return white >= black ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
  }

  Color forPriority(Priority priority) {
    switch (priority) {
      case Priority.high:
        return priorityHigh;
      case Priority.medium:
        return priorityMedium;
      case Priority.low:
        return priorityLow;
      case Priority.none:
        return neutral;
    }
  }

  /// 1-2 low, 3 mid, 4-5 high. A missing rating gets the neutral colour.
  Color forRating(int? rating) {
    if (rating == null || rating <= 0) {
      return neutral;
    }
    if (rating <= 2) {
      return ratingLow;
    }
    if (rating == 3) {
      return ratingMid;
    }
    return ratingHigh;
  }
}

/// The light set. Hues are spread around the wheel so no two statuses look
/// alike: grey, amber, blue, green, magenta, orange, red.
const StatusColors _lightStatusColors = StatusColors(
  unread: Color(0xFF6E737A),
  toBeRead: Color(0xFFCC981F),
  reading: Color(0xFF255585),
  read: Color(0xFF235C3B),
  rereading: Color(0xFF994599),
  onHold: Color(0xFFA8551E),
  dropped: Color(0xFF752126),
  pending: Color(0xFF007A66),
  priorityHigh: Color(0xFF752126),
  priorityMedium: Color(0xFF9A6508),
  priorityLow: Color(0xFF1E5B34),
  ratingLow: Color(0xFF752126),
  ratingMid: Color(0xFF9A6508),
  ratingHigh: Color(0xFF1E5B34),
  neutral: Color(0xFF6E737A),
);

/// The dark set: the same hues, lifted so they stand out on a dark page.
const StatusColors _darkStatusColors = StatusColors(
  unread: Color(0xFF8E959E),
  toBeRead: Color(0xFFE0A722),
  reading: Color(0xFF3376B8),
  read: Color(0xFF3C9E65),
  rereading: Color(0xFFB853B8),
  onHold: Color(0xFFCC6825),
  dropped: Color(0xFFA82F37),
  pending: Color(0xFF00A594),
  priorityHigh: Color(0xFFD05A64),
  priorityMedium: Color(0xFFE0B447),
  priorityLow: Color(0xFF5FBF87),
  ratingLow: Color(0xFFD05A64),
  ratingMid: Color(0xFFE0B447),
  ratingHigh: Color(0xFF5FBF87),
  neutral: Color(0xFF8E959E),
);

/// Picks the light or dark set that fits the palette.
StatusColors statusColorsFor(AppPalette palette) =>
    palette.isDark ? _darkStatusColors : _lightStatusColors;
