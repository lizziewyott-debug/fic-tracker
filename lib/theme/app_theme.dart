/// Builds a Material 3 [ThemeData] from an [AppPalette].
///
/// Every colour on screen comes from the palette, so each of the 30 themes
/// looks the same on Windows, phone and tablet. Text colours always match the
/// palette, which keeps the 4.5:1 contrast tested in
/// test/theme_contrast_test.dart.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'palettes.dart';

/// Red that stays visible on light and dark palettes.
const Color _errorLight = Color(0xFF8C1D18);
const Color _errorDark = Color(0xFFFFB4AB);

TextTheme _buildTextTheme(AppPalette palette) {
  final TextTheme base = palette.isDark
      ? Typography.material2021().white
      : Typography.material2021().black;
  final TextTheme coloured =
      base.apply(bodyColor: palette.text, displayColor: palette.text);
  return coloured.copyWith(
    bodySmall: coloured.bodySmall?.copyWith(color: palette.mutedText),
    labelSmall: coloured.labelSmall?.copyWith(color: palette.mutedText),
    labelMedium: coloured.labelMedium?.copyWith(color: palette.mutedText),
  );
}

ThemeData buildAppTheme(AppPalette palette) {
  final bool dark = palette.isDark;
  final Brightness brightness = dark ? Brightness.dark : Brightness.light;

  final Color onAccent = contrastRatio(Colors.white, palette.accent) >= 4.5
      ? Colors.white
      : Colors.black;

  // Text drawn on a chip or a table header.
  final Color onSurfaceAlt =
      contrastRatio(palette.text, palette.surfaceAlt) >= 4.5
          ? palette.text
          : (dark ? Colors.white : Colors.black);

  final Color error = dark ? _errorDark : _errorLight;
  final Color onError = dark ? const Color(0xFF690005) : Colors.white;

  final ColorScheme scheme = ColorScheme(
    brightness: brightness,
    primary: palette.primary,
    onPrimary: palette.onPrimary,
    primaryContainer: palette.surfaceAlt,
    onPrimaryContainer: onSurfaceAlt,
    secondary: palette.accent,
    onSecondary: onAccent,
    secondaryContainer: palette.surfaceAlt,
    onSecondaryContainer: onSurfaceAlt,
    tertiary: palette.accent,
    onTertiary: onAccent,
    error: error,
    onError: onError,
    surface: palette.surface,
    onSurface: palette.text,
    surfaceContainerHighest: palette.surfaceAlt,
    onSurfaceVariant: palette.mutedText,
    outline: palette.border,
    outlineVariant: palette.border,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: palette.text,
    onInverseSurface: palette.background,
    inversePrimary: palette.accent,
    surfaceTint: Colors.transparent,
  );

  final TextTheme textTheme = _buildTextTheme(palette);
  final RoundedRectangleBorder cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
    side: BorderSide(color: palette.border),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.background,
    cardColor: palette.surface,
    dividerColor: palette.border,
    disabledColor: palette.mutedText.withValues(alpha: 0.5),
    hintColor: palette.mutedText,
    textTheme: textTheme,
    primaryTextTheme: _buildTextTheme(palette),
    splashColor: palette.accent.withValues(alpha: 0.12),
    highlightColor: palette.accent.withValues(alpha: 0.08),
    visualDensity: VisualDensity.adaptivePlatformDensity,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      foregroundColor: palette.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      iconTheme: IconThemeData(color: palette.text),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        color: palette.text,
        fontWeight: FontWeight.w600,
      ),
      systemOverlayStyle:
          dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: palette.text),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: palette.text),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      modalBackgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceAlt,
      selectedColor: palette.accent,
      disabledColor: palette.surfaceAlt.withValues(alpha: 0.5),
      side: BorderSide(color: palette.border),
      labelStyle: textTheme.labelLarge?.copyWith(color: onSurfaceAlt),
      secondaryLabelStyle: textTheme.labelLarge?.copyWith(color: onAccent),
      checkmarkColor: onAccent,
      deleteIconColor: palette.mutedText,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface,
      hintStyle: textTheme.bodyMedium?.copyWith(color: palette.mutedText),
      labelStyle: textTheme.bodyMedium?.copyWith(color: palette.mutedText),
      floatingLabelStyle:
          textTheme.bodyMedium?.copyWith(color: palette.primary),
      errorStyle: textTheme.bodySmall?.copyWith(color: error),
      prefixIconColor: palette.mutedText,
      suffixIconColor: palette.mutedText,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: error, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    ),
    dividerTheme: DividerThemeData(
      color: palette.border,
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: palette.accent,
      textColor: palette.text,
      subtitleTextStyle:
          textTheme.bodySmall?.copyWith(color: palette.mutedText),
      selectedTileColor: palette.surfaceAlt,
      selectedColor: palette.primary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    iconTheme: IconThemeData(color: palette.text),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: dark ? palette.surfaceAlt : palette.text,
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: dark ? palette.text : palette.background,
      ),
      actionTextColor: dark ? palette.accent : palette.accent,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: textTheme.bodyMedium?.copyWith(color: palette.text),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.border),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(palette.surface),
        surfaceTintColor:
            const WidgetStatePropertyAll<Color>(Colors.transparent),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: palette.primary,
      foregroundColor: palette.onPrimary,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.primary,
      linearTrackColor: palette.surfaceAlt,
      circularTrackColor: palette.surfaceAlt,
      refreshBackgroundColor: palette.surface,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: palette.primary,
      selectionColor: palette.accent.withValues(alpha: 0.28),
      selectionHandleColor: palette.primary,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? palette.surfaceAlt : palette.text,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.border),
      ),
      textStyle: textTheme.bodySmall?.copyWith(
        color: dark ? palette.text : palette.background,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll<Color>(
        palette.mutedText.withValues(alpha: 0.5),
      ),
      trackColor: WidgetStatePropertyAll<Color>(palette.surfaceAlt),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? palette.primary : null,
      ),
      checkColor: WidgetStatePropertyAll<Color>(palette.onPrimary),
      side: BorderSide(color: palette.border, width: 1.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) => states.contains(WidgetState.selected)
            ? palette.onPrimary
            : palette.mutedText,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) => states.contains(WidgetState.selected)
            ? palette.primary
            : palette.surfaceAlt,
      ),
      trackOutlineColor: WidgetStatePropertyAll<Color>(palette.border),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith<Color?>(
        (Set<WidgetState> states) =>
            states.contains(WidgetState.selected) ? palette.primary : null,
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: palette.text,
      unselectedLabelColor: palette.mutedText,
      indicatorColor: palette.primary,
      dividerColor: palette.border,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surface,
      indicatorColor: palette.surfaceAlt,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll<TextStyle?>(
        textTheme.labelMedium?.copyWith(color: palette.text),
      ),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>(
        (Set<WidgetState> states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? palette.primary
              : palette.mutedText,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? palette.onPrimary
              : palette.text,
        ),
        backgroundColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? palette.primary
              : palette.surface,
        ),
        side: WidgetStatePropertyAll<BorderSide>(
          BorderSide(color: palette.border),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: palette.primary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.primary,
        foregroundColor: palette.onPrimary,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.primary,
        side: BorderSide(color: palette.border),
      ),
    ),
  );
}
