/// The "Start here" card at the top of Settings.
library;

import 'package:flutter/material.dart';

import '../../../app.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../demo_screen.dart';
import '../language_screen.dart';
import '../profiles_screen.dart';

/// The first steps, kept at the top of Settings.
List<Widget> settingsStartHere(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  final ThemeData theme = c.theme;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: 'Start here',
      children: <Widget>[
        Text(
          'The three things most people do first: sign in to AO3, try '
          'the app with a made-up library, and choose whose library '
          'this is.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (!scope.demoMode)
              OutlinedButton.icon(
                key: const ValueKey<String>('quick-sign-in'),
                onPressed: a.openAo3,
                icon: const Icon(Icons.login, size: 18),
                label: const Text('Sign in to AO3'),
              ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-demo'),
              onPressed: () => DemoModeScreen.open(context),
              icon: const Icon(Icons.science_outlined, size: 18),
              label: const Text('Try the demo library'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-profiles'),
              onPressed: () => ProfilesScreen.open(context),
              icon: const Icon(Icons.people_outline, size: 18),
              label: const Text('Profiles'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-language'),
              onPressed: () => LanguageScreen.open(context),
              icon: const Icon(Icons.translate, size: 18),
              label: const Text('Language'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
