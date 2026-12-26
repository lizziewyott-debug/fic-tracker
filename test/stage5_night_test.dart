/// Stage 5: the reader night mode, its times, follow-system and colours.
library;

import 'package:fic_tracker/core/reader/reader_colours.dart';
import 'package:fic_tracker/core/reader/reader_settings.dart';
import 'package:fic_tracker/theme/app_theme.dart';
import 'package:fic_tracker/theme/palettes.dart';
import 'package:fic_tracker/theme/theme_controller.dart';
import 'package:fic_tracker/ui/reader/reader_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('night mode settings', () {
    test('the usual settings still have night mode off', () {
      const ReaderSettings settings = ReaderSettings();
      expect(settings.nightMode, ReaderNightMode.off);
      expect(settings.nightStartMinutes, 21 * 60);
      expect(settings.nightEndMinutes, 7 * 60);
      expect(settings.isNightAt(DateTime(2026, 12, 26, 23)), isFalse);
      expect(settings.usesOwnColours, isFalse);
    });

    test('night mode choice and times survive encode and decode', () {
      const ReaderSettings settings = ReaderSettings(
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 22 * 60 + 30,
        nightEndMinutes: 6 * 60 + 15,
      );
      final ReaderSettings back = ReaderSettings.decode(settings.encode());
      expect(back.nightMode, ReaderNightMode.schedule);
      expect(back.nightStartMinutes, 22 * 60 + 30);
      expect(back.nightEndMinutes, 6 * 60 + 15);
      expect(back.usesOwnColours, isTrue);
    });

    test('an old settings line without night fields opens with night off', () {
      final ReaderSettings old = ReaderSettings.decode(
          '{"font":"serif","fontSize":22,"sepia":true,"flow":"pages"}');
      expect(old.fontSize, 22);
      expect(old.sepia, isTrue);
      expect(old.nightMode, ReaderNightMode.off);
      expect(old.nightStartMinutes, 21 * 60);
    });

    test('bad night times fall back to the defaults', () {
      final ReaderSettings back = ReaderSettings.decode(
          '{"nightMode":"schedule","nightStartMinutes":-5,"nightEndMinutes":9999}');
      expect(back.nightMode, ReaderNightMode.schedule);
      expect(back.nightStartMinutes, 21 * 60);
      expect(back.nightEndMinutes, 7 * 60);
    });
  });

  group('when night mode turns on', () {
    test('follow the system uses the system dark setting', () {
      const ReaderSettings settings =
          ReaderSettings(nightMode: ReaderNightMode.system);
      final DateTime noon = DateTime(2026, 12, 26, 12);
      expect(settings.isNightAt(noon, systemDark: true), isTrue);
      expect(settings.isNightAt(noon, systemDark: false), isFalse);
    });

    test('a time range over midnight is on late and early', () {
      const ReaderSettings settings = ReaderSettings(
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 21 * 60,
        nightEndMinutes: 7 * 60,
      );
      expect(settings.isNightAt(DateTime(2026, 12, 26, 20, 59)), isFalse);
      expect(settings.isNightAt(DateTime(2026, 12, 26, 21, 0)), isTrue);
      expect(settings.isNightAt(DateTime(2026, 12, 26, 23, 30)), isTrue);
      expect(settings.isNightAt(DateTime(2026, 12, 27, 0, 5)), isTrue);
      expect(settings.isNightAt(DateTime(2026, 12, 27, 6, 59)), isTrue);
      expect(settings.isNightAt(DateTime(2026, 12, 27, 7, 0)), isFalse);
    });

    test('a daytime range works, and equal start and end is never on', () {
      const ReaderSettings day = ReaderSettings(
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 13 * 60,
        nightEndMinutes: 15 * 60,
      );
      expect(day.isNightAt(DateTime(2026, 12, 26, 13, 30)), isTrue);
      expect(day.isNightAt(DateTime(2026, 12, 26, 12, 30)), isFalse);
      expect(day.isNightAt(DateTime(2026, 12, 26, 15, 0)), isFalse);

      const ReaderSettings alwaysOff = ReaderSettings(
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 600,
        nightEndMinutes: 600,
      );
      expect(alwaysOff.isNightAt(DateTime(2026, 12, 26, 10, 0)), isFalse);
    });
  });

  group('reader colours', () {
    final ThemeData light = buildAppTheme(AppPalette.blush);
    final ThemeData dark = buildAppTheme(AppPalette.midnightBlue);

    test('scheduled night draws warm, dim paper and wins over sepia', () {
      const ReaderSettings settings = ReaderSettings(
        sepia: true,
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 21 * 60,
        nightEndMinutes: 7 * 60,
      );
      final ReaderColours night = ReaderColours.forBrightness(
        light,
        settings,
        dark: false,
        now: DateTime(2026, 12, 26, 22),
      );
      expect(night.background, const Color(0xFF1C1712));
      expect(night.text, const Color(0xFFE6D8C3));
      final ReaderColours day = ReaderColours.forBrightness(
        light,
        settings,
        dark: false,
        now: DateTime(2026, 12, 26, 12),
      );
      expect(day.background, const Color(0xFFF4ECD8));
    });

    test('follow the system uses the dark warm colours only in the dark', () {
      const ReaderSettings settings =
          ReaderSettings(nightMode: ReaderNightMode.system);
      final ReaderColours darkMode = ReaderColours.forBrightness(
        dark,
        settings,
        dark: true,
        now: DateTime(2026, 12, 26, 12),
      );
      expect(darkMode.background, const Color(0xFF1C1712));
      final ReaderColours lightMode = ReaderColours.forBrightness(
        light,
        settings,
        dark: false,
        now: DateTime(2026, 12, 26, 12),
      );
      expect(lightMode.background, light.colorScheme.surface);
    });

    test('high contrast still wins at night', () {
      const ReaderSettings settings = ReaderSettings(
        highContrast: true,
        nightMode: ReaderNightMode.schedule,
        nightStartMinutes: 21 * 60,
        nightEndMinutes: 7 * 60,
      );
      final ReaderColours colours = ReaderColours.forBrightness(
        dark,
        settings,
        dark: true,
        now: DateTime(2026, 12, 26, 23),
      );
      expect(colours.background, Colors.black);
      expect(colours.text, Colors.white);
    });
  });

  testWidgets('the settings sheet saves a night mode choice',
      (WidgetTester tester) async {
    late TestLibrary library;
    late ThemeController themes;
    await tester.runAsync(() async {
      library = await TestLibrary.open();
      themes = ThemeController(library.settings);
      await themes.load();
    });
    addTearDown(library.dispose);
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ValueNotifier<int> revision = ValueNotifier<int>(0);
    addTearDown(revision.dispose);
    ReaderSettings? result;

    await tester.pumpWidget(testApp(
      database: library.database,
      workDao: library.workDao,
      settings: library.settings,
      themes: themes,
      libraryRevision: revision,
      rootFolder: library.directory.path,
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: FilledButton(
              key: const ValueKey<String>('open-reader-settings'),
              onPressed: () async {
                result = await showReaderSettingsSheet(
                    context, const ReaderSettings());
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester
        .tap(find.byKey(const ValueKey<String>('open-reader-settings')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 200));

    expect(
        find.byKey(const ValueKey<String>('reader-night-off')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-night-system')),
        findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('reader-night-schedule')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey<String>('reader-night-start')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('reader-night-end')), findsOneWidget);
    expect(find.textContaining('Starts 21:00'), findsOneWidget);
    expect(find.textContaining('Ends 07:00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('reader-night-system')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('reader-settings-save')));
    await tester
        .tap(find.byKey(const ValueKey<String>('reader-settings-save')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 200));
    expect(result, isNotNull);
    expect(result!.nightMode, ReaderNightMode.system);
  });
}
