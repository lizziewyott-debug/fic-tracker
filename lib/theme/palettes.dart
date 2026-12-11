/// The built-in colour themes, plus custom theme helpers.
///
/// Rules from MASTER_PROMPT.md:
/// - Light, Dark and "Follow system".
/// - In a colour theme the background itself is a colour, with matching accents.
/// - AO3 Light looks like AO3's default skin (white, deep red #990000).
/// - AO3 Dark looks like AO3's Reversi skin. No AO3 logo is used.
/// - Text must stay readable, so every built-in palette keeps body and muted
///   text at 4.5:1 or better against its background. Custom palettes may fail
///   that check; the theme picker shows a readability warning for them.
library;

import 'dart:ui' show Color;

/// Which side of the picker a palette belongs to.
enum PaletteFamily { light, dark, ao3Light, ao3Dark }

/// WCAG 2.1 contrast ratio between two colours. 4.5:1 is the readable minimum
/// for body text, 3:1 for large text and shapes.
double contrastRatio(Color a, Color b) {
  final double la = a.computeLuminance();
  final double lb = b.computeLuminance();
  final double lighter = la > lb ? la : lb;
  final double darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// One complete set of colours.
class AppPalette {
  const AppPalette({
    required this.id,
    required this.name,
    required this.family,
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.primary,
    required this.onPrimary,
    required this.text,
    required this.mutedText,
    required this.border,
    required this.accent,
    this.isCustom = false,
  });

  /// Stable key saved in settings. Never change it for a built-in palette.
  final String id;
  final String name;
  final PaletteFamily family;

  /// The page background. In a colour theme this is a colour, not white.
  final Color background;

  /// Cards, sheets and dialogs.
  final Color surface;

  /// Chips, table headers, soft fills.
  final Color surfaceAlt;

  final Color primary;
  final Color onPrimary;
  final Color text;
  final Color mutedText;
  final Color border;

  /// A softer colour for icons and decoration.
  final Color accent;

  /// True for palettes the user made. These may fail the readability check.
  final bool isCustom;

  bool get isDark =>
      family == PaletteFamily.dark || family == PaletteFamily.ao3Dark;

  /// Contrast of body text against the background.
  double get bodyContrast => contrastRatio(text, background);

  /// Contrast of muted text against the background.
  double get mutedContrast => contrastRatio(mutedText, background);

  bool get isReadable => bodyContrast >= 4.5 && mutedContrast >= 4.5;

  AppPalette copyWith({
    String? id,
    String? name,
    PaletteFamily? family,
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? primary,
    Color? onPrimary,
    Color? text,
    Color? mutedText,
    Color? border,
    Color? accent,
    bool? isCustom,
  }) {
    return AppPalette(
      id: id ?? this.id,
      name: name ?? this.name,
      family: family ?? this.family,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      text: text ?? this.text,
      mutedText: mutedText ?? this.mutedText,
      border: border ?? this.border,
      accent: accent ?? this.accent,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'id': id,
      'name': name,
      'family': family.name,
      'background': background.toARGB32(),
      'surface': surface.toARGB32(),
      'surfaceAlt': surfaceAlt.toARGB32(),
      'primary': primary.toARGB32(),
      'onPrimary': onPrimary.toARGB32(),
      'text': text.toARGB32(),
      'mutedText': mutedText.toARGB32(),
      'border': border.toARGB32(),
      'accent': accent.toARGB32(),
      'isCustom': isCustom,
    };
  }

  static Color _colour(Object? value, Color fallback) {
    if (value is int) {
      return Color(value);
    }
    return fallback;
  }

  static PaletteFamily _family(Object? value, bool dark) {
    for (final PaletteFamily family in PaletteFamily.values) {
      if (family.name == value?.toString()) {
        return family;
      }
    }
    return dark ? PaletteFamily.dark : PaletteFamily.light;
  }

  factory AppPalette.fromJson(Map<String, Object?> json) {
    final bool looksDark =
        json['family'] == 'dark' || json['family'] == 'ao3Dark';
    final AppPalette base =
        looksDark ? darkPalettes.first : lightPalettes.first;
    return AppPalette(
      id: (json['id'] as String?) ?? 'custom',
      name: (json['name'] as String?) ?? 'Custom',
      family: _family(json['family'], looksDark),
      background: _colour(json['background'], base.background),
      surface: _colour(json['surface'], base.surface),
      surfaceAlt: _colour(json['surfaceAlt'], base.surfaceAlt),
      primary: _colour(json['primary'], base.primary),
      onPrimary: _colour(json['onPrimary'], base.onPrimary),
      text: _colour(json['text'], base.text),
      mutedText: _colour(json['mutedText'], base.mutedText),
      border: _colour(json['border'], base.border),
      accent: _colour(json['accent'], base.accent),
      isCustom: json['isCustom'] == true,
    );
  }

  static const AppPalette blush = AppPalette(
    id: 'blush',
    name: 'Blush',
    family: PaletteFamily.light,
    background: Color(0xFFF6CFD7),
    surface: Color(0xFFFCE3E8),
    surfaceAlt: Color(0xFFE6B3BD),
    primary: Color(0xFF57212C),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1415),
    mutedText: Color(0xFF4F3A3F),
    border: Color(0xFFC78B97),
    accent: Color(0xFF6B2936),
  );
  static const AppPalette sage = AppPalette(
    id: 'sage',
    name: 'Sage',
    family: PaletteFamily.light,
    background: Color(0xFFCFF6CF),
    surface: Color(0xFFE3FCE3),
    surfaceAlt: Color(0xFFB3E6B3),
    primary: Color(0xFF215721),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF141C14),
    mutedText: Color(0xFF3A4F3A),
    border: Color(0xFF8BC78B),
    accent: Color(0xFF296B29),
  );
  static const AppPalette sky = AppPalette(
    id: 'sky',
    name: 'Sky',
    family: PaletteFamily.light,
    background: Color(0xFFCFE6F6),
    surface: Color(0xFFE3F2FC),
    surfaceAlt: Color(0xFFB3D0E6),
    primary: Color(0xFF214057),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF14191C),
    mutedText: Color(0xFF3A464F),
    border: Color(0xFF8BAEC7),
    accent: Color(0xFF294F6B),
  );
  static const AppPalette lavender = AppPalette(
    id: 'lavender',
    name: 'Lavender',
    family: PaletteFamily.light,
    background: Color(0xFFDFCFF6),
    surface: Color(0xFFEEE3FC),
    surfaceAlt: Color(0xFFC8B3E6),
    primary: Color(0xFF372157),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF17141C),
    mutedText: Color(0xFF433A4F),
    border: Color(0xFFA48BC7),
    accent: Color(0xFF44296B),
  );
  static const AppPalette butter = AppPalette(
    id: 'butter',
    name: 'Butter',
    family: PaletteFamily.light,
    background: Color(0xFFF6EECF),
    surface: Color(0xFFFCF7E3),
    surfaceAlt: Color(0xFFE6DBB3),
    primary: Color(0xFF574C21),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1A14),
    mutedText: Color(0xFF4F4B3A),
    border: Color(0xFFC7BB8B),
    accent: Color(0xFF6B5E29),
  );
  static const AppPalette peach = AppPalette(
    id: 'peach',
    name: 'Peach',
    family: PaletteFamily.light,
    background: Color(0xFFF6DCCF),
    surface: Color(0xFFFCECE3),
    surfaceAlt: Color(0xFFE6C4B3),
    primary: Color(0xFF573321),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1614),
    mutedText: Color(0xFF4F413A),
    border: Color(0xFFC79F8B),
    accent: Color(0xFF6B3F29),
  );
  static const AppPalette mint = AppPalette(
    id: 'mint',
    name: 'Mint',
    family: PaletteFamily.light,
    background: Color(0xFFCFF6E9),
    surface: Color(0xFFE3FCF4),
    surfaceAlt: Color(0xFFB3E6D5),
    primary: Color(0xFF215745),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF141C19),
    mutedText: Color(0xFF3A4F48),
    border: Color(0xFF8BC7B3),
    accent: Color(0xFF296B55),
  );
  static const AppPalette rose = AppPalette(
    id: 'rose',
    name: 'Rose',
    family: PaletteFamily.light,
    background: Color(0xFFF6CFDF),
    surface: Color(0xFFFCE3EE),
    surfaceAlt: Color(0xFFE6B3C8),
    primary: Color(0xFF572137),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1417),
    mutedText: Color(0xFF4F3A43),
    border: Color(0xFFC78BA4),
    accent: Color(0xFF6B2944),
  );
  static const AppPalette periwinkle = AppPalette(
    id: 'periwinkle',
    name: 'Periwinkle',
    family: PaletteFamily.light,
    background: Color(0xFFCFCFF6),
    surface: Color(0xFFE3E3FC),
    surfaceAlt: Color(0xFFB3B3E6),
    primary: Color(0xFF212157),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF14141C),
    mutedText: Color(0xFF3A3A4F),
    border: Color(0xFF8B8BC7),
    accent: Color(0xFF29296B),
  );
  static const AppPalette seafoam = AppPalette(
    id: 'seafoam',
    name: 'Seafoam',
    family: PaletteFamily.light,
    background: Color(0xFFCFF6F0),
    surface: Color(0xFFE3FCF8),
    surfaceAlt: Color(0xFFB3E6DD),
    primary: Color(0xFF21574E),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF141C1B),
    mutedText: Color(0xFF3A4F4C),
    border: Color(0xFF8BC7BD),
    accent: Color(0xFF296B60),
  );
  static const AppPalette apricot = AppPalette(
    id: 'apricot',
    name: 'Apricot',
    family: PaletteFamily.light,
    background: Color(0xFFF6E4CF),
    surface: Color(0xFFFCF1E3),
    surfaceAlt: Color(0xFFE6CEB3),
    primary: Color(0xFF573E21),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1814),
    mutedText: Color(0xFF4F453A),
    border: Color(0xFFC7AB8B),
    accent: Color(0xFF6B4C29),
  );
  static const AppPalette lilac = AppPalette(
    id: 'lilac',
    name: 'Lilac',
    family: PaletteFamily.light,
    background: Color(0xFFECCFF6),
    surface: Color(0xFFF6E3FC),
    surfaceAlt: Color(0xFFD9B3E6),
    primary: Color(0xFF492157),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1A141C),
    mutedText: Color(0xFF4A3A4F),
    border: Color(0xFFB88BC7),
    accent: Color(0xFF5A296B),
  );
  static const AppPalette sand = AppPalette(
    id: 'sand',
    name: 'Sand',
    family: PaletteFamily.light,
    background: Color(0xFFF6EACF),
    surface: Color(0xFFFCF5E3),
    surfaceAlt: Color(0xFFE6D6B3),
    primary: Color(0xFF574721),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1A14),
    mutedText: Color(0xFF4F493A),
    border: Color(0xFFC7B58B),
    accent: Color(0xFF6B5729),
  );
  static const AppPalette coral = AppPalette(
    id: 'coral',
    name: 'Coral',
    family: PaletteFamily.light,
    background: Color(0xFFF6D4CF),
    surface: Color(0xFFFCE7E3),
    surfaceAlt: Color(0xFFE6BAB3),
    primary: Color(0xFF572821),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF1C1514),
    mutedText: Color(0xFF4F3D3A),
    border: Color(0xFFC7938B),
    accent: Color(0xFF6B3229),
  );
  static const AppPalette plum = AppPalette(
    id: 'plum',
    name: 'Plum',
    family: PaletteFamily.dark,
    background: Color(0xFF22171F),
    surface: Color(0xFF2F232B),
    surfaceAlt: Color(0xFF3C2E37),
    primary: Color(0xFF572747),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4C8E5),
    mutedText: Color(0xFFB89EAF),
    border: Color(0xFF52414C),
    accent: Color(0xFFBD559A),
  );
  static const AppPalette forest = AppPalette(
    id: 'forest',
    name: 'Forest',
    family: PaletteFamily.dark,
    background: Color(0xFF17221B),
    surface: Color(0xFF232F27),
    surfaceAlt: Color(0xFF2E3C32),
    primary: Color(0xFF275737),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFC8F4D6),
    mutedText: Color(0xFF9EB8A6),
    border: Color(0xFF415247),
    accent: Color(0xFF55BD78),
  );
  static const AppPalette midnightBlue = AppPalette(
    id: 'midnight_blue',
    name: 'Midnight Blue',
    family: PaletteFamily.dark,
    background: Color(0xFF171A22),
    surface: Color(0xFF23262F),
    surfaceAlt: Color(0xFF2E313C),
    primary: Color(0xFF273357),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFC8D3F4),
    mutedText: Color(0xFF9EA4B8),
    border: Color(0xFF414552),
    accent: Color(0xFF556FBD),
  );
  static const AppPalette wine = AppPalette(
    id: 'wine',
    name: 'Wine',
    family: PaletteFamily.dark,
    background: Color(0xFF221719),
    surface: Color(0xFF2F2325),
    surfaceAlt: Color(0xFF3C2E30),
    primary: Color(0xFF57272F),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4C8CF),
    mutedText: Color(0xFFB89EA2),
    border: Color(0xFF524144),
    accent: Color(0xFFBD5566),
  );
  static const AppPalette deepTeal = AppPalette(
    id: 'deep_teal',
    name: 'Deep Teal',
    family: PaletteFamily.dark,
    background: Color(0xFF172122),
    surface: Color(0xFF232D2F),
    surfaceAlt: Color(0xFF2E3A3C),
    primary: Color(0xFF274F57),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFC8ECF4),
    mutedText: Color(0xFF9EB3B8),
    border: Color(0xFF414F52),
    accent: Color(0xFF55ABBD),
  );
  static const AppPalette cocoa = AppPalette(
    id: 'cocoa',
    name: 'Cocoa',
    family: PaletteFamily.dark,
    background: Color(0xFF221D17),
    surface: Color(0xFF2F2923),
    surfaceAlt: Color(0xFF3C342E),
    primary: Color(0xFF573D27),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4DCC8),
    mutedText: Color(0xFFB8AA9E),
    border: Color(0xFF524941),
    accent: Color(0xFFBD8555),
  );
  static const AppPalette eggplant = AppPalette(
    id: 'eggplant',
    name: 'Eggplant',
    family: PaletteFamily.dark,
    background: Color(0xFF201722),
    surface: Color(0xFF2C232F),
    surfaceAlt: Color(0xFF382E3C),
    primary: Color(0xFF4B2757),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFE9C8F4),
    mutedText: Color(0xFFB19EB8),
    border: Color(0xFF4E4152),
    accent: Color(0xFFA355BD),
  );
  static const AppPalette moss = AppPalette(
    id: 'moss',
    name: 'Moss',
    family: PaletteFamily.dark,
    background: Color(0xFF1C2217),
    surface: Color(0xFF282F23),
    surfaceAlt: Color(0xFF343C2E),
    primary: Color(0xFF3B5727),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFDAF4C8),
    mutedText: Color(0xFFA9B89E),
    border: Color(0xFF485241),
    accent: Color(0xFF80BD55),
  );
  static const AppPalette navy = AppPalette(
    id: 'navy',
    name: 'Navy',
    family: PaletteFamily.dark,
    background: Color(0xFF171C22),
    surface: Color(0xFF23282F),
    surfaceAlt: Color(0xFF2E343C),
    primary: Color(0xFF273B57),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFC8DAF4),
    mutedText: Color(0xFF9EA9B8),
    border: Color(0xFF414852),
    accent: Color(0xFF5580BD),
  );
  static const AppPalette crimson = AppPalette(
    id: 'crimson',
    name: 'Crimson',
    family: PaletteFamily.dark,
    background: Color(0xFF221718),
    surface: Color(0xFF2F2324),
    surfaceAlt: Color(0xFF3C2E2F),
    primary: Color(0xFF57272B),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4C8CB),
    mutedText: Color(0xFFB89EA0),
    border: Color(0xFF524143),
    accent: Color(0xFFBD555E),
  );
  static const AppPalette slateBlue = AppPalette(
    id: 'slate_blue',
    name: 'Slate Blue',
    family: PaletteFamily.dark,
    background: Color(0xFF171922),
    surface: Color(0xFF23252F),
    surfaceAlt: Color(0xFF2E303C),
    primary: Color(0xFF272F57),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFC8CFF4),
    mutedText: Color(0xFF9EA2B8),
    border: Color(0xFF414452),
    accent: Color(0xFF5566BD),
  );
  static const AppPalette espresso = AppPalette(
    id: 'espresso',
    name: 'Espresso',
    family: PaletteFamily.dark,
    background: Color(0xFF221B17),
    surface: Color(0xFF2F2723),
    surfaceAlt: Color(0xFF3C322E),
    primary: Color(0xFF573727),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4D6C8),
    mutedText: Color(0xFFB8A69E),
    border: Color(0xFF524741),
    accent: Color(0xFFBD7855),
  );
  static const AppPalette mulberry = AppPalette(
    id: 'mulberry',
    name: 'Mulberry',
    family: PaletteFamily.dark,
    background: Color(0xFF221721),
    surface: Color(0xFF2F232D),
    surfaceAlt: Color(0xFF3C2E3A),
    primary: Color(0xFF57274F),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4C8EC),
    mutedText: Color(0xFFB89EB3),
    border: Color(0xFF52414F),
    accent: Color(0xFFBD55AB),
  );
  static const AppPalette burntOrange = AppPalette(
    id: 'burnt_orange',
    name: 'Burnt Orange',
    family: PaletteFamily.dark,
    background: Color(0xFF221B17),
    surface: Color(0xFF2F2723),
    surfaceAlt: Color(0xFF3C332E),
    primary: Color(0xFF573827),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFF4D8C8),
    mutedText: Color(0xFFB8A79E),
    border: Color(0xFF524741),
    accent: Color(0xFFBD7B55),
  );
  static const AppPalette ao3Light = AppPalette(
    id: 'ao3_light',
    name: 'AO3 Light',
    family: PaletteFamily.ao3Light,
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFFAFAFA),
    surfaceAlt: Color(0xFFF4EEEE),
    primary: Color(0xFF990000),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFF2A2A2A),
    mutedText: Color(0xFF5A5A5A),
    border: Color(0xFFDDDDDD),
    accent: Color(0xFF990000),
  );
  static const AppPalette ao3Dark = AppPalette(
    id: 'ao3_dark',
    name: 'AO3 Dark',
    family: PaletteFamily.ao3Dark,
    background: Color(0xFF1B1B1B),
    surface: Color(0xFF262626),
    surfaceAlt: Color(0xFF303030),
    primary: Color(0xFF990000),
    onPrimary: Color(0xFFFFFFFF),
    text: Color(0xFFE8E8E8),
    mutedText: Color(0xFFB4B4B4),
    border: Color(0xFF3A3A3A),
    accent: Color(0xFFD65656),
  );

  /// The 14 light colour themes.
  static const List<AppPalette> lightPalettes = <AppPalette>[
    blush,
    sage,
    sky,
    lavender,
    butter,
    peach,
    mint,
    rose,
    periwinkle,
    seafoam,
    apricot,
    lilac,
    sand,
    coral,
  ];

  /// The 14 dark colour themes.
  static const List<AppPalette> darkPalettes = <AppPalette>[
    plum,
    forest,
    midnightBlue,
    wine,
    deepTeal,
    cocoa,
    eggplant,
    moss,
    navy,
    crimson,
    slateBlue,
    espresso,
    mulberry,
    burntOrange,
  ];

  /// Every built-in palette: light, dark and the two AO3 looks.
  static List<AppPalette> get all => <AppPalette>[
        ...lightPalettes,
        ...darkPalettes,
        ao3Light,
        ao3Dark,
      ];

  /// Palettes on one side of the picker, with the AO3 look last.
  static List<AppPalette> forBrightness({required bool dark}) => dark
      ? <AppPalette>[...darkPalettes, ao3Dark]
      : <AppPalette>[...lightPalettes, ao3Light];

  /// Finds a palette by its saved id, falling back to the first of that side.
  static AppPalette byId(String id, {required bool dark}) {
    for (final AppPalette palette in all) {
      if (palette.id == id) {
        return palette;
      }
    }
    return dark ? darkPalettes.first : lightPalettes.first;
  }

  @override
  String toString() => name;
}
