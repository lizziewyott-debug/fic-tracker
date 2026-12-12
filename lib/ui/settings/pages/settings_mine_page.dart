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

/// The Just for me page of Settings.
List<Widget> settingsMinePage(SettingsPageContext c) {
  final BuildContext context = c.context;
  return <Widget>[
    SettingsCard(
      title: 'Just for me',
      children: <Widget>[
        const Text(
          'The language of the menus and the help, more than one '
          'library with its own sign-in, a made-up library for '
          'screenshots, and the Windows extras. All of them are yours '
          'on this device only.',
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
              label: const Text('Language'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-profiles'),
              onPressed: () => ProfilesScreen.open(context),
              icon: const Icon(Icons.people_outline, size: 18),
              label: const Text('Profiles'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-demo'),
              onPressed: () => DemoModeScreen.open(context),
              icon: const Icon(Icons.science_outlined, size: 18),
              label: const Text('Demo mode'),
            ),
            if (Platform.isWindows)
              OutlinedButton.icon(
                key: const ValueKey<String>('open-windows-extras'),
                onPressed: () => WindowsExtrasScreen.open(context),
                icon: const Icon(Icons.desktop_windows_outlined, size: 18),
                label: const Text('Windows extras'),
              ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
