/// The Settings page "mine": Just for me.
library;

import 'package:flutter/material.dart';
import 'dart:io';

import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../demo_screen.dart';
import '../language_screen.dart';
import '../profiles_screen.dart';
import '../windows_extras_screen.dart';
import '../../../core/i18n/strings.dart';

/// The Just for me page of Settings.
List<Widget> settingsMinePage(SettingsPageContext c) {
  final BuildContext context = c.context;
  return <Widget>[
    SettingsCard(
      title: tr('screen.settings.settings.screen.just_for_me'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.mine.page.the_language_of_the_menus_and'),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-language'),
              onPressed: () => LanguageScreen.open(context),
              icon: const Icon(Icons.translate, size: 18),
              label: Text(tr('language.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-profiles'),
              onPressed: () => ProfilesScreen.open(context),
              icon: const Icon(Icons.people_outline, size: 18),
              label: Text(tr('screen.settings.profiles.screen.profiles')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-demo'),
              onPressed: () => DemoModeScreen.open(context),
              icon: const Icon(Icons.science_outlined, size: 18),
              label: Text(tr('screen.settings.demo.screen.demo_mode')),
            ),
            if (Platform.isWindows)
              OutlinedButton.icon(
                key: const ValueKey<String>('open-windows-extras'),
                onPressed: () => WindowsExtrasScreen.open(context),
                icon: const Icon(Icons.desktop_windows_outlined, size: 18),
                label: Text(
                    tr('screen.settings.windows.extras.screen.windows_extras')),
              ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
