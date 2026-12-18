/// The Settings page "ao3": AO3 and sync.
library;

import 'package:flutter/material.dart';

import '../../../app.dart';
import '../../../theme/palettes.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../search/search_screen.dart';
import '../../share/shelf_import_screen.dart';
import '../saved_pages_screen.dart';
import '../public_bookmarks_screen.dart';
import '../sample_removal_screen.dart';
import '../../../core/i18n/strings.dart';

/// The AO3 and sync page of Settings.
List<Widget> settingsAo3Page(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  final ThemeData theme = c.theme;
  final AppPalette palette = c.palette;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: tr('settings.ao3.title'),
      children: <Widget>[
        if (scope.demoMode) ...<Widget>[
          Text(
            tr('screen.settings.pages.settings.ao3.page.demo_mode_is_on_your_ao3'),
            key: const ValueKey<String>('settings-demo-note'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.mutedText,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          tr('screen.settings.pages.settings.ao3.page.sign_in_to_ao3_import_your'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-ao3'),
              onPressed: a.openAo3,
              icon: const Icon(Icons.cloud_sync_outlined),
              label: Text(tr('settings.ao3.open')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-saved-pages'),
              onPressed: () => SavedPagesScreen.open(context),
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('Import from saved pages'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-public-bookmarks'),
              onPressed: () => PublicBookmarksScreen.open(context),
              icon: const Icon(Icons.public, size: 18),
              label: const Text('Another user\'s bookmarks'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-sample-removal'),
              onPressed: () => SampleRemovalScreen.open(context),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('Sample bookmarks and import undo'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: tr('settings.find.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.ao3.page.one_search_box_looks_in_titles'),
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
              label: Text(tr('help.finding.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-shelf-import'),
              onPressed: () => ShelfImportScreen.open(context),
              icon: const Icon(Icons.playlist_add, size: 18),
              label: Text(tr('settings.find.shelf')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
