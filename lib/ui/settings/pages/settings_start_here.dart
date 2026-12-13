/// The "Start here" card at the top of Settings.
library;

import 'package:flutter/material.dart';

import '../../../app.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../demo_screen.dart';
import '../language_screen.dart';
import '../profiles_screen.dart';
import '../../../core/i18n/strings.dart';

/// The first steps, kept at the top of Settings.
List<Widget> settingsStartHere(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  final ThemeData theme = c.theme;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: tr('screen.settings.pages.settings.start.here.start_here'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.start.here.the_three_things_most_people_do'),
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
                label: Text(tr('screen.auth.sign.in.screen.sign_in_to_ao3')),
              ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-demo'),
              onPressed: () => DemoModeScreen.open(context),
              icon: const Icon(Icons.science_outlined, size: 18),
              label: Text(
                  tr('screen.library.library.screen.try_the_demo_library')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-profiles'),
              onPressed: () => ProfilesScreen.open(context),
              icon: const Icon(Icons.people_outline, size: 18),
              label: Text(tr('screen.settings.profiles.screen.profiles')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('quick-language'),
              onPressed: () => LanguageScreen.open(context),
              icon: const Icon(Icons.translate, size: 18),
              label: Text(tr('language.title')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
