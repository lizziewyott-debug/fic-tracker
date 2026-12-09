/// Checks the colour rules from MASTER_PROMPT.md hold for every theme.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/status_colors.dart';
import 'package:flutter/material.dart' show Brightness, ThemeData;
import 'package:flutter_test/flutter_test.dart';

List<double> _rgb(Color colour) =>
    <double>[colour.r * 255, colour.g * 255, colour.b * 255];

double _distance(Color a, Color b) {
  final List<double> x = _rgb(a);
  final List<double> y = _rgb(b);
  final double dr = x[0] - y[0];
  final double dg = x[1] - y[1];
  final double db = x[2] - y[2];
  return math.sqrt(dr * dr + dg * dg + db * db);
}

const List<String> _lightNames = <String>[
  'Blush',
  'Sage',
  'Sky',
  'Lavender',
  'Butter',
  'Peach',
  'Mint',
  'Rose',
  'Periwinkle',
  'Seafoam',
  'Apricot',
  'Lilac',
  'Sand',
  'Coral',
];

const List<String> _darkNames = <String>[
  'Plum',
  'Forest',
  'Midnight Blue',
  'Wine',
  'Deep Teal',
  'Cocoa',
  'Eggplant',
  'Moss',
  'Navy',
  'Crimson',
  'Slate Blue',
  'Espresso',
  'Mulberry',
  'Burnt Orange',
];

void main() {
  test('there are 14 light and 14 dark palettes with the required names', () {
    expect(
      AppPalette.lightPalettes.length,
      14,
      reason: 'MASTER_PROMPT.md lists 14 light colour themes',
    );
    expect(
      AppPalette.darkPalettes.length,
      14,
      reason: 'MASTER_PROMPT.md lists 14 dark colour themes',
    );
    expect(
      AppPalette.lightPalettes.map((AppPalette p) => p.name).toList(),
      _lightNames,
      reason: 'light theme names must match the prompt, in order',
    );
    expect(
      AppPalette.darkPalettes.map((AppPalette p) => p.name).toList(),
      _darkNames,
      reason: 'dark theme names must match the prompt, in order',
    );
    expect(AppPalette.ao3Light.name, 'AO3 Light');
    expect(AppPalette.ao3Dark.name, 'AO3 Dark');
    expect(AppPalette.ao3Light.id, 'ao3_light');
    expect(AppPalette.ao3Dark.id, 'ao3_dark');
  });

  test('palette ids are unique and lookups work', () {
    final List<String> ids =
        AppPalette.all.map((AppPalette p) => p.id).toList();
    expect(
      ids.toSet().length,
      ids.length,
      reason: 'two palettes share an id, so settings could load the wrong one',
    );
    for (final AppPalette palette in AppPalette.all) {
      expect(
        AppPalette.byId(palette.id, dark: palette.isDark).id,
        palette.id,
        reason: 'byId(${palette.id}) did not find the palette',
      );
    }
    expect(
      AppPalette.byId('missing', dark: true).id,
      AppPalette.darkPalettes.first.id,
      reason: 'an unknown id must fall back to the first dark palette',
    );
    expect(
      AppPalette.byId('missing', dark: false).id,
      AppPalette.lightPalettes.first.id,
      reason: 'an unknown id must fall back to the first light palette',
    );
    expect(
      AppPalette.all.length,
      30,
      reason: '14 light + 14 dark + AO3 Light + AO3 Dark',
    );
  });

  test('AO3 Light and AO3 Dark use the AO3 look', () {
    expect(
      AppPalette.ao3Light.background,
      const Color(0xFFFFFFFF),
      reason: 'AO3 Light has a white page',
    );
    expect(
      AppPalette.ao3Light.primary,
      const Color(0xFF990000),
      reason: 'AO3 Light uses AO3 deep red #990000',
    );
    expect(
      AppPalette.ao3Dark.primary,
      const Color(0xFF990000),
      reason: 'AO3 Dark (Reversi) uses AO3 deep red #990000',
    );
    expect(AppPalette.ao3Light.isDark, isFalse);
    expect(AppPalette.ao3Dark.isDark, isTrue);
  });

  test('every built-in palette keeps text readable', () {
    for (final AppPalette palette in AppPalette.all) {
      expect(
        palette.bodyContrast,
        greaterThanOrEqualTo(4.5),
        reason:
            '${palette.name}: text on background is only '
            '${palette.bodyContrast.toStringAsFixed(2)}:1, needs 4.5:1',
      );
      expect(
        palette.mutedContrast,
        greaterThanOrEqualTo(4.5),
        reason:
            '${palette.name}: muted text on background is only '
            '${palette.mutedContrast.toStringAsFixed(2)}:1, needs 4.5:1',
      );
      expect(
        palette.isReadable,
        isTrue,
        reason: '${palette.name} must pass the readability check',
      );
      expect(
        contrastRatio(palette.onPrimary, palette.primary),
        greaterThanOrEqualTo(4.5),
        reason:
            '${palette.name}: text on the primary colour is only '
            '${contrastRatio(palette.onPrimary, palette.primary).toStringAsFixed(2)}:1',
      );
      expect(
        contrastRatio(palette.text, palette.surface),
        greaterThanOrEqualTo(4.5),
        reason:
            '${palette.name}: text on cards is only '
            '${contrastRatio(palette.text, palette.surface).toStringAsFixed(2)}:1',
      );
    }
  });

  test('a colour theme draws the background as a colour', () {
    for (final AppPalette palette in AppPalette.lightPalettes) {
      expect(
        palette.background,
        isNot(const Color(0xFFFFFFFF)),
        reason: '${palette.name}: a colour theme must not use a plain white page',
      );
    }
    for (final AppPalette palette in AppPalette.darkPalettes) {
      expect(
        palette.background,
        isNot(const Color(0xFF000000)),
        reason: '${palette.name}: a colour theme must not use a plain black page',
      );
    }
  });

  test('palettes survive a JSON round trip, custom ones too', () {
    for (final AppPalette palette in AppPalette.all) {
      final AppPalette copy = AppPalette.fromJson(palette.toJson());
      expect(copy.id, palette.id, reason: '${palette.name}: id changed');
      expect(copy.name, palette.name, reason: '${palette.name}: name changed');
      expect(
        copy.family,
        palette.family,
        reason: '${palette.name}: family changed',
      );
      expect(
        copy.background.toARGB32(),
        palette.background.toARGB32(),
        reason: '${palette.name}: background changed',
      );
      expect(
        copy.surface.toARGB32(),
        palette.surface.toARGB32(),
        reason: '${palette.name}: surface changed',
      );
      expect(
        copy.surfaceAlt.toARGB32(),
        palette.surfaceAlt.toARGB32(),
        reason: '${palette.name}: surfaceAlt changed',
      );
      expect(
        copy.primary.toARGB32(),
        palette.primary.toARGB32(),
        reason: '${palette.name}: primary changed',
      );
      expect(
        copy.onPrimary.toARGB32(),
        palette.onPrimary.toARGB32(),
        reason: '${palette.name}: onPrimary changed',
      );
      expect(
        copy.text.toARGB32(),
        palette.text.toARGB32(),
        reason: '${palette.name}: text changed',
      );
      expect(
        copy.mutedText.toARGB32(),
        palette.mutedText.toARGB32(),
        reason: '${palette.name}: mutedText changed',
      );
      expect(
        copy.border.toARGB32(),
        palette.border.toARGB32(),
        reason: '${palette.name}: border changed',
      );
      expect(
        copy.accent.toARGB32(),
        palette.accent.toARGB32(),
        reason: '${palette.name}: accent changed',
      );
    }

    const AppPalette custom = AppPalette(
      id: 'custom_1',
      name: 'My theme',
      family: PaletteFamily.dark,
      background: Color(0xFF14203A),
      surface: Color(0xFF1B2A47),
      surfaceAlt: Color(0xFF24365A),
      primary: Color(0xFF7FA6E8),
      onPrimary: Color(0xFF08111F),
      text: Color(0xFFF0F4FF),
      mutedText: Color(0xFFB5C4DE),
      border: Color(0xFF3A4E77),
      accent: Color(0xFF9FC0F5),
      isCustom: true,
    );
    final AppPalette copy = AppPalette.fromJson(custom.toJson());
    expect(copy.id, 'custom_1');
    expect(copy.name, 'My theme');
    expect(copy.isCustom, isTrue);
    expect(copy.family, PaletteFamily.dark);
    expect(copy.background.toARGB32(), custom.background.toARGB32());
    expect(copy.text.toARGB32(), custom.text.toARGB32());
  });

  test('custom palettes are allowed to fail the readability check', () {
    const AppPalette unreadable = AppPalette(
      id: 'custom_low_contrast',
      name: 'Low contrast',
      family: PaletteFamily.light,
      background: Color(0xFFD8D4C8),
      surface: Color(0xFFDDD9CE),
      surfaceAlt: Color(0xFFCBC6B8),
      primary: Color(0xFFB9B2A0),
      onPrimary: Color(0xFFCFC9BA),
      text: Color(0xFFA9A395),
      mutedText: Color(0xFFB5AFA0),
      border: Color(0xFFC2BCAD),
      accent: Color(0xFFBDB6A5),
      isCustom: true,
    );
    expect(
      unreadable.isReadable,
      isFalse,
      reason: 'the theme picker needs an example that fails the check',
    );
    expect(unreadable.bodyContrast, lessThan(4.5));
  });

  test('status colours are easy to tell apart and keep their labels readable',
      () {
    for (final AppPalette palette in AppPalette.all) {
      final StatusColors colours = statusColorsFor(palette);
      for (final ReadingStatus status in ReadingStatus.values) {
        final Color colour = colours.forReadingStatus(status);
        final double contrast = contrastRatio(colours.textOn(colour), colour);
        expect(
          contrast,
          greaterThanOrEqualTo(4.5),
          reason:
              '${palette.name} / ${status.label}: the label on the status '
              'colour is only ${contrast.toStringAsFixed(2)}:1',
        );
      }

      for (final ReadingStatus a in ReadingStatus.values) {
        for (final ReadingStatus b in ReadingStatus.values) {
          if (a.index >= b.index) {
            continue;
          }
          final double gap = _distance(
            colours.forReadingStatus(a),
            colours.forReadingStatus(b),
          );
          expect(
            gap,
            greaterThanOrEqualTo(60),
            reason:
                '${palette.name}: ${a.label} and ${b.label} colours are too '
                'close (${gap.toStringAsFixed(1)}), they must differ by 60+',
          );
        }
      }
    }
  });

  test('priority and rating colours keep their labels readable', () {
    for (final AppPalette palette in AppPalette.all) {
      final StatusColors colours = statusColorsFor(palette);
      for (final Priority priority in Priority.values) {
        final Color colour = colours.forPriority(priority);
        expect(
          contrastRatio(colours.textOn(colour), colour),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.name} / ${priority.label}: priority label contrast',
        );
      }
      for (final int? rating in <int?>[null, 1, 2, 3, 4, 5]) {
        final Color colour = colours.forRating(rating);
        expect(
          contrastRatio(colours.textOn(colour), colour),
          greaterThanOrEqualTo(4.5),
          reason: '${palette.name} / rating $rating: rating label contrast',
        );
      }
      expect(
        colours.forRating(null),
        colours.neutral,
        reason: 'a work with no rating must get the neutral colour',
      );
      expect(
        colours.forPriority(Priority.none),
        colours.neutral,
        reason: 'a work with no priority must get the neutral colour',
      );
    }
  });

  test('the light and dark status sets match the palette side', () {
    final StatusColors light = statusColorsFor(AppPalette.lightPalettes.first);
    final StatusColors dark = statusColorsFor(AppPalette.darkPalettes.first);
    expect(
      light.read,
      isNot(dark.read),
      reason: 'dark themes need lifted status colours to stay visible',
    );
    expect(
      statusColorsFor(AppPalette.ao3Dark).read,
      dark.read,
      reason: 'AO3 Dark is a dark theme',
    );
  });

  test('buildAppTheme follows the palette brightness and colours', () {
    for (final AppPalette palette in AppPalette.all) {
      final ThemeData theme = buildAppTheme(palette);
      expect(
        theme.colorScheme.brightness,
        palette.isDark ? Brightness.dark : Brightness.light,
        reason: '${palette.name}: theme brightness must match the palette',
      );
      expect(
        theme.scaffoldBackgroundColor.toARGB32(),
        palette.background.toARGB32(),
        reason: '${palette.name}: the page must use the palette background',
      );
      expect(
        theme.colorScheme.surface.toARGB32(),
        palette.surface.toARGB32(),
        reason: '${palette.name}: cards must use the palette surface',
      );
      expect(theme.useMaterial3, isTrue);
    }
  });
}
