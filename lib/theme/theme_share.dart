/// A theme as a file: export one of my themes, and read one back.
///
/// The file holds colours and a name in plain JSON. It is read as data, never
/// run, and a file that does not fit the format exactly is refused with a
/// plain sentence. Nothing in a file can point the app at a web address or a
/// folder.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:path/path.dart' as p;

import 'palettes.dart';

/// The version of the theme file format. A file with another number is
/// refused, so a newer file is never half read.
const int kThemeFileVersion = 1;

/// The ending of a theme file.
const String kThemeFileExtension = 'fictheme';

/// A file bigger than this is refused before it is read.
const int kThemeFileMaxBytes = 20 * 1024;

/// The name of the format, so a theme file is easy to tell from other JSON.
const String kThemeFileMark = 'ficTrackerTheme';

/// The colour keys, in the order the file uses.
const List<String> kThemeColourKeys = <String>[
  'background',
  'surface',
  'surfaceAlt',
  'primary',
  'onPrimary',
  'text',
  'mutedText',
  'border',
  'accent',
];

/// The theme read from a file, or the reason it was refused.
class ThemeFileResult {
  const ThemeFileResult.ok(AppPalette this.palette) : error = null;
  const ThemeFileResult.failed(String this.error) : palette = null;

  final AppPalette? palette;

  /// A plain sentence for the screen. Set only when the file was refused.
  final String? error;

  bool get isOk => palette != null;
}

/// The text of a theme file for [palette].
///
/// Colours are written as `#AARRGGBB`, so the file stays readable in a text
/// editor. Unknown fields are not written and nothing else is added.
String encodeThemeFile(AppPalette palette) {
  return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
    kThemeFileMark: kThemeFileVersion,
    'name': palette.name.trim(),
    'theme': <String, Object?>{
      'isDark': palette.isDark,
      'family': palette.family.name,
      for (final String key in kThemeColourKeys)
        key: _hex(_colourOf(palette, key)),
    },
  });
}

/// The file name for [palette], safe on Windows and Android.
String themeFileName(AppPalette palette) {
  final String clean = palette.name
      .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  // A name made only of dashes or spaces would give a file nobody can find.
  final bool hasLetterOrDigit = RegExp(r'[A-Za-z0-9]').hasMatch(clean);
  final String base = hasLetterOrDigit ? clean : 'theme';
  final String short = base.length <= 40 ? base : base.substring(0, 40);
  return '$short.$kThemeFileExtension';
}

/// Reads and checks the text of a theme file.
ThemeFileResult parseThemeText(String text) {
  const String notAMark = 'This file is not a Fic Tracker theme.';
  if (text.trim().isEmpty) {
    return const ThemeFileResult.failed(notAMark);
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return const ThemeFileResult.failed(notAMark);
  }
  if (decoded is! Map) {
    return const ThemeFileResult.failed(notAMark);
  }
  final Object? version = decoded[kThemeFileMark];
  if (version is! int) {
    return const ThemeFileResult.failed(notAMark);
  }
  if (version != kThemeFileVersion) {
    return const ThemeFileResult.failed(
      'This theme file comes from a newer Fic Tracker. Update the app, or ask '
      'for a theme file from this version.',
    );
  }
  final Object? rawName = decoded['name'];
  final String name = rawName is String ? rawName.trim() : '';
  if (name.isEmpty || name.length > 40) {
    return const ThemeFileResult.failed(
      'This theme file has no name, or the name is longer than 40 letters.',
    );
  }
  final Object? theme = decoded['theme'];
  if (theme is! Map) {
    return const ThemeFileResult.failed('This theme file has no theme in it.');
  }
  final Object? isDark = theme['isDark'];
  if (isDark is! bool) {
    return const ThemeFileResult.failed(
      'This theme file does not say whether the theme is light or dark.',
    );
  }
  final Map<String, Color> colours = <String, Color>{};
  for (final String key in kThemeColourKeys) {
    final Color? colour = _parseHex(theme[key]);
    if (colour == null) {
      return const ThemeFileResult.failed(
        'A colour in this theme file is not valid. A colour looks like '
        '#1B1B1B or #FF1B1B1B.',
      );
    }
    colours[key] = colour;
  }
  final AppPalette palette = AppPalette(
    id: 'custom_file',
    name: name,
    family: isDark ? PaletteFamily.dark : PaletteFamily.light,
    background: colours['background']!,
    surface: colours['surface']!,
    surfaceAlt: colours['surfaceAlt']!,
    primary: colours['primary']!,
    onPrimary: colours['onPrimary']!,
    text: colours['text']!,
    mutedText: colours['mutedText']!,
    border: colours['border']!,
    accent: colours['accent']!,
    isCustom: true,
  );
  return ThemeFileResult.ok(palette);
}

/// Reads one theme file from the disk. A missing or very large file is
/// refused without being read.
Future<ThemeFileResult> readThemeFile(String path) async {
  try {
    final File file = File(path);
    final int size = await file.length();
    if (size > kThemeFileMaxBytes) {
      return const ThemeFileResult.failed(
        'This file is too big to be a theme file.',
      );
    }
    return parseThemeText(await file.readAsString());
  } on FileSystemException {
    return const ThemeFileResult.failed('This theme file could not be read.');
  } on Object {
    return const ThemeFileResult.failed('This theme file could not be read.');
  }
}

/// Writes [palette] as a theme file in [folder]. Returns the file path.
Future<String> writeThemeFile(AppPalette palette, String folder) async {
  final Directory where = Directory(folder);
  await where.create(recursive: true);
  String target = p.join(where.path, themeFileName(palette));
  String base = p.basenameWithoutExtension(target);
  for (int n = 2; File(target).existsSync(); n++) {
    target = p.join(where.path, '$base ($n).$kThemeFileExtension');
  }
  await File(target).writeAsString(encodeThemeFile(palette));
  return target;
}

Color _colourOf(AppPalette palette, String key) {
  switch (key) {
    case 'background':
      return palette.background;
    case 'surface':
      return palette.surface;
    case 'surfaceAlt':
      return palette.surfaceAlt;
    case 'primary':
      return palette.primary;
    case 'onPrimary':
      return palette.onPrimary;
    case 'text':
      return palette.text;
    case 'mutedText':
      return palette.mutedText;
    case 'border':
      return palette.border;
    default:
      return palette.accent;
  }
}

String _hex(Color colour) {
  final String digits =
      colour.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
  return '#$digits';
}

/// Accepts '#RRGGBB' and '#AARRGGBB'. Anything else is not a colour.
Color? _parseHex(Object? value) {
  if (value is! String) {
    return null;
  }
  String text = value.trim();
  if (text.startsWith('#')) {
    text = text.substring(1);
  }
  if (text.length != 6 && text.length != 8) {
    return null;
  }
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
    return null;
  }
  final int number = int.parse(text, radix: 16);
  return Color(text.length == 6 ? 0xFF000000 | number : number);
}
