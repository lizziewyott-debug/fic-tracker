/// The colours the reader draws with: my theme, sepia, high contrast, or the
/// warm dim night mode.
library;

import 'package:flutter/material.dart';

import 'reader_settings.dart';

class ReaderColours {
  const ReaderColours({
    required this.background,
    required this.panel,
    required this.text,
    required this.muted,
    required this.accent,
  });

  final Color background;
  final Color panel;
  final Color text;
  final Color muted;
  final Color accent;

  /// Picks the colours for the theme, the settings, and the time of day.
  static ReaderColours of(
    BuildContext context,
    ReaderSettings settings, {
    DateTime? now,
  }) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    return forBrightness(theme, settings, dark: dark, now: now);
  }

  /// The same choice without a BuildContext, for tests and for callers that
  /// already know the theme.
  static ReaderColours forBrightness(
    ThemeData theme,
    ReaderSettings settings, {
    required bool dark,
    DateTime? now,
  }) {
    if (settings.highContrast) {
      return ReaderColours(
        background: dark ? Colors.black : Colors.white,
        panel: dark ? const Color(0xFF111111) : const Color(0xFFF2F2F2),
        text: dark ? Colors.white : Colors.black,
        muted: dark ? const Color(0xFFDDDDDD) : const Color(0xFF333333),
        accent: dark ? const Color(0xFFFFD24A) : const Color(0xFF6A2C4F),
      );
    }
    if (settings.isNightAt(now ?? DateTime.now(), systemDark: dark)) {
      return const ReaderColours(
        background: Color(0xFF1C1712),
        panel: Color(0xFF2A221A),
        text: Color(0xFFE6D8C3),
        muted: Color(0xFFB8A68E),
        accent: Color(0xFFE0A458),
      );
    }
    if (settings.sepia) {
      return const ReaderColours(
        background: Color(0xFFF4ECD8),
        panel: Color(0xFFEADFC5),
        text: Color(0xFF3B3226),
        muted: Color(0xFF6B5D49),
        accent: Color(0xFF8A5A2B),
      );
    }
    final ColorScheme scheme = theme.colorScheme;
    return ReaderColours(
      background: scheme.surface,
      panel: scheme.surfaceContainerHighest,
      text: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      accent: scheme.primary,
    );
  }
}
