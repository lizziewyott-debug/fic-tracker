/// How the reader looks, remembered between sessions.
///
/// These choices belong to me, not to the file, so a story always opens the way
/// I like it. They are saved in the settings table, which a backup carries too.
library;

import 'dart:convert';

/// The letter shapes the reader offers.
enum ReaderFont {
  serif('Book serif'),
  sans('Plain sans'),
  mono('Even width'),
  dyslexia('Easy-read (dyslexia friendly)');

  const ReaderFont(this.label);

  final String label;

  static ReaderFont fromDb(Object? value) {
    for (final ReaderFont font in ReaderFont.values) {
      if (font.name == value?.toString()) {
        return font;
      }
    }
    return ReaderFont.serif;
  }
}

/// How a story moves: down the page, or one page at a time.
enum ReaderFlow {
  scroll('Scroll down'),
  pages('Turn pages');

  const ReaderFlow(this.label);

  final String label;

  static ReaderFlow fromDb(Object? value) {
    for (final ReaderFlow flow in ReaderFlow.values) {
      if (flow.name == value?.toString()) {
        return flow;
      }
    }
    return ReaderFlow.scroll;
  }
}

class ReaderSettings {
  const ReaderSettings({
    this.font = ReaderFont.serif,
    this.fontSize = 19,
    this.lineHeight = 1.5,
    this.margin = 24,
    this.sepia = false,
    this.highContrast = false,
    this.rulerOn = false,
    this.rulerAt = 0.42,
    this.flow = ReaderFlow.scroll,
    this.wordsPerMinute = 230,
    this.keepAwake = false,
  });

  final ReaderFont font;

  /// Letter size in points, from 14 to 34.
  final double fontSize;

  /// Space between lines, from 1.2 to 2.4.
  final double lineHeight;

  /// Space at the sides of the text, from 8 to 80.
  final double margin;

  /// Warm paper colour, easier on the eyes at night.
  final bool sepia;

  /// Black on white or white on black, for the most readable contrast.
  final bool highContrast;

  final bool rulerOn;

  /// Where the ruler sits down the page, from 0 (top) to 1 (bottom).
  final double rulerAt;

  final ReaderFlow flow;

  /// My reading speed, used for the time estimate.
  final int wordsPerMinute;

  final bool keepAwake;

  ReaderSettings copyWith({
    ReaderFont? font,
    double? fontSize,
    double? lineHeight,
    double? margin,
    bool? sepia,
    bool? highContrast,
    bool? rulerOn,
    double? rulerAt,
    ReaderFlow? flow,
    int? wordsPerMinute,
    bool? keepAwake,
  }) {
    return ReaderSettings(
      font: font ?? this.font,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      margin: margin ?? this.margin,
      sepia: sepia ?? this.sepia,
      highContrast: highContrast ?? this.highContrast,
      rulerOn: rulerOn ?? this.rulerOn,
      rulerAt: rulerAt ?? this.rulerAt,
      flow: flow ?? this.flow,
      wordsPerMinute: wordsPerMinute ?? this.wordsPerMinute,
      keepAwake: keepAwake ?? this.keepAwake,
    );
  }

  /// True when the reader should draw its own light paper colours.
  bool get usesOwnColours => sepia || highContrast;

  String encode() => jsonEncode(<String, Object?>{
        'font': font.name,
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'margin': margin,
        'sepia': sepia,
        'highContrast': highContrast,
        'rulerOn': rulerOn,
        'rulerAt': rulerAt,
        'flow': flow.name,
        'wordsPerMinute': wordsPerMinute,
        'keepAwake': keepAwake,
      });

  static ReaderSettings decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const ReaderSettings();
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const ReaderSettings();
      }
      double number(String key, double fallback, double low, double high) {
        final Object? value = decoded[key];
        final double parsed = value is num ? value.toDouble() : fallback;
        return parsed < low ? low : (parsed > high ? high : parsed);
      }

      final int wpm = (decoded['wordsPerMinute'] as num?)?.toInt() ?? 230;
      return ReaderSettings(
        font: ReaderFont.fromDb(decoded['font']),
        fontSize: number('fontSize', 19, 14, 34),
        lineHeight: number('lineHeight', 1.5, 1.2, 2.4),
        margin: number('margin', 24, 8, 80),
        sepia: decoded['sepia'] == true,
        highContrast: decoded['highContrast'] == true,
        rulerOn: decoded['rulerOn'] == true,
        rulerAt: number('rulerAt', 0.42, 0, 1),
        flow: ReaderFlow.fromDb(decoded['flow']),
        wordsPerMinute: wpm < 80 ? 80 : (wpm > 600 ? 600 : wpm),
        keepAwake: decoded['keepAwake'] == true,
      );
    } on Object {
      return const ReaderSettings();
    }
  }

  /// Time left in a story at my own speed, in plain words.
  String timeLeft(int words, {double fractionLeft = 1}) {
    final int left = (words * (fractionLeft.isNaN ? 1 : fractionLeft)).round();
    final int minutes =
        (left / (wordsPerMinute <= 0 ? 230 : wordsPerMinute)).ceil();
    if (minutes <= 0) {
      return 'No time left';
    }
    if (minutes < 60) {
      return '$minutes min left';
    }
    final int hours = minutes ~/ 60;
    final int rest = minutes % 60;
    return rest == 0 ? '$hours h left' : '$hours h $rest min left';
  }
}
