/// The Settings page "reading": Reading and downloads.
library;

import 'package:flutter/material.dart';

import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../reading/reading_plan_screen.dart';
import '../../../core/i18n/strings.dart';

/// The Reading and downloads page of Settings.
List<Widget> settingsReadingPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final ThemeData theme = c.theme;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: tr('settings.downloads.open'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.reading.page.save_ao3_own_story_files_read'),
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
              label: Text(tr('settings.downloads.open')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-quotes'),
              onPressed: a.openQuotes,
              icon: const Icon(Icons.format_quote),
              label: Text(tr('settings.downloads.quotes')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-reading-plans'),
              onPressed: () => ReadingPlanScreen.open(context),
              icon: const Icon(Icons.event_available_outlined, size: 18),
              label: Text(tr('settings.downloads.plans')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
