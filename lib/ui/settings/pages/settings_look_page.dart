/// The Settings page "look": Look and feel.
library;

import 'package:flutter/material.dart';

import '../../../theme/palettes.dart';
import '../../../core/models/enums.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../theme_share_screen.dart';
import '../../../core/i18n/strings.dart';

/// The Look and feel page of Settings.
List<Widget> settingsLookPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final ThemeData theme = c.theme;
  final AppPalette palette = c.palette;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: tr('settings.appearance.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.look.page.pick_how_fic_tracker_looks_each'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            SegmentedButton<ThemeBrightnessMode>(
              key: const ValueKey<String>('theme-mode'),
              segments: <ButtonSegment<ThemeBrightnessMode>>[
                ButtonSegment<ThemeBrightnessMode>(
                  value: ThemeBrightnessMode.light,
                  label: Text(tr('settings.appearance.light')),
                ),
                ButtonSegment<ThemeBrightnessMode>(
                  value: ThemeBrightnessMode.dark,
                  label: Text(tr('settings.appearance.dark')),
                ),
                ButtonSegment<ThemeBrightnessMode>(
                  value: ThemeBrightnessMode.system,
                  label: Text(tr('settings.appearance.system')),
                ),
              ],
              selected: <ThemeBrightnessMode>{a.mode},
              showSelectedIcon: false,
              onSelectionChanged: (Set<ThemeBrightnessMode> value) {
                if (value.isNotEmpty) {
                  a.setMode(value.first);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        MergeSemantics(
          child: InkWell(
            key: const ValueKey<String>('open-theme-picker'),
            onTap: a.openThemePicker,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: <Widget>[
                  SwatchRow(palettes: <AppPalette>[
                    AppPalette.lightPalettes.contains(a.lightPalette)
                        ? a.lightPalette
                        : a.lightPalette,
                    a.darkPalette,
                  ]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('screen.settings.pages.settings.look.page.light_theme_value1',
                              <String, String>{'value1': a.lightPalette.name}),
                          style: theme.textTheme.bodyMedium,
                        ),
                        Text(
                          tr('screen.settings.pages.settings.look.page.dark_theme_value1',
                              <String, String>{'value1': a.darkPalette.name}),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            TextButton.icon(
              onPressed: a.openThemePicker,
              icon: const Icon(Icons.palette_outlined),
              label: Text(tr('settings.appearance.choose')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-theme-files'),
              onPressed: () => ThemeShareScreen.open(context),
              icon: const Icon(Icons.import_export, size: 18),
              label: Text(tr('screen.settings.theme.share.screen.theme_files')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
