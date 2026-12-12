/// The Settings page "ao3": AO3 and sync.
library;

import 'package:flutter/material.dart';

import '../../../app.dart';
import '../../../theme/palettes.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../search/search_screen.dart';
import '../../share/shelf_import_screen.dart';

/// The AO3 and sync page of Settings.
List<Widget> settingsAo3Page(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  final ThemeData theme = c.theme;
  final AppPalette palette = c.palette;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: 'AO3 and sync',
      children: <Widget>[
        if (scope.demoMode) ...<Widget>[
          Text(
            'Demo mode is on. Your AO3 account is not used here.',
            key: const ValueKey<String>('settings-demo-note'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.mutedText,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          'Sign in to AO3, import your bookmarks and choose how often '
          'Fic Tracker checks for new chapters.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey<String>('open-ao3'),
          onPressed: a.openAo3,
          icon: const Icon(Icons.cloud_sync_outlined),
          label: const Text('Open AO3 and sync'),
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: 'Find and bring in',
      children: <Widget>[
        const Text(
          'One search box looks in titles, authors, tags, your notes, '
          'your highlights and quotes, your reviews, and the text of '
          'the fics saved on this device. You can also open a friend\'s '
          'recommendation list and add its fics to To Be Read.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-search-everything'),
              onPressed: () => SearchScreen.open(context),
              icon: const Icon(Icons.manage_search, size: 18),
              label: const Text('Search everything'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-shelf-import'),
              onPressed: () => ShelfImportScreen.open(context),
              icon: const Icon(Icons.playlist_add, size: 18),
              label: const Text('Import a shared shelf'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
