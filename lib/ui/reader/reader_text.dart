/// Builds the styled text for one paragraph, with my highlights drawn in.
library;

import 'package:flutter/material.dart';

import '../../core/reader/book.dart';
import '../../core/reader/reader_store.dart';

/// One paragraph as a rich text span.
///
/// Highlights are drawn as a background behind the marked words. The original
/// words never change: a mark only changes how they look.
TextSpan buildBlockSpan({
  required BookBlock block,
  required List<ReaderMark> marks,
  required TextStyle style,
  required Color highlight,
  required Color highlightText,
}) {
  final String text = block.text;
  final List<_Range> ranges = <_Range>[];
  for (final ReaderMark mark in marks) {
    final int? start = mark.startOffset;
    final int? end = mark.endOffset;
    if (start == null || end == null || end <= start) {
      continue;
    }
    final int from = start.clamp(0, text.length);
    final int to = end.clamp(0, text.length);
    if (to > from) {
      ranges.add(_Range(from, to));
    }
  }
  if (ranges.isEmpty) {
    return TextSpan(text: text, style: style);
  }

  ranges.sort((_Range a, _Range b) => a.start.compareTo(b.start));
  final List<TextSpan> spans = <TextSpan>[];
  int at = 0;
  for (final _Range range in ranges) {
    if (range.start > at) {
      spans.add(TextSpan(text: text.substring(at, range.start)));
    }
    final int from = range.start < at ? at : range.start;
    if (range.end > from) {
      spans.add(TextSpan(
        text: text.substring(from, range.end),
        style: style.copyWith(backgroundColor: highlight, color: highlightText),
      ));
      at = range.end;
    }
  }
  if (at < text.length) {
    spans.add(TextSpan(text: text.substring(at)));
  }
  return TextSpan(style: style, children: spans);
}

class _Range {
  const _Range(this.start, this.end);

  final int start;
  final int end;
}
