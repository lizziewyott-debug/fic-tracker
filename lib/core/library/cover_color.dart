/// The automatic cover colour for a work, based on its first fandom.
///
/// No image is loaded. The same fandom always gets the same colour. The colour
/// is dark enough for white text at 4.5:1, so it works in every theme.
library;

import 'package:flutter/material.dart';

/// A stable 32-bit hash, so a fandom keeps its colour between runs.
int _stableHash(String text) {
  int hash = 0x811c9dc5;
  for (final int unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// The cover colour for [fandom]. An empty name still gets one fixed colour.
Color coverColorForFandom(String? fandom) {
  final String clean = (fandom ?? '').trim().toLowerCase();
  final int hash = _stableHash(clean);
  final double hue = (hash % 360).toDouble();
  final double saturation = 0.46 + ((hash >> 9) % 14) / 100;
  double lightness = 0.30 + ((hash >> 15) % 5) / 100;
  Color colour = HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  // Keep white words on the cover readable, even for bright hues.
  while (_contrast(colour, Colors.white) < 4.5 && lightness > 0.08) {
    lightness -= 0.02;
    colour = HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  }
  return colour;
}

double _contrast(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double lighter = la > lb ? la : lb;
  final double darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
