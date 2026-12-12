/// The Settings page "reading": Reading and downloads.
library;

import 'package:flutter/material.dart';

import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../reading/reading_plan_screen.dart';

/// The Reading and downloads page of Settings.
List<Widget> settingsReadingPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final ThemeData theme = c.theme;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: 'Downloads and reading',
      children: <Widget>[
        Text(
          'Save AO3\'s own story files, read them offline, and keep your '
          'place, bookmarks and quotes.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-downloads'),
              onPressed: a.openDownloads,
              icon: const Icon(Icons.download_for_offline_outlined),
              label: const Text('Downloads and reading'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-quotes'),
              onPressed: a.openQuotes,
              icon: const Icon(Icons.format_quote),
              label: const Text('My quotes'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reading-plans'),
              onPressed: () => ReadingPlanScreen.open(context),
              icon: const Icon(Icons.event_available_outlined, size: 18),
              label: const Text('Reading plans'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
