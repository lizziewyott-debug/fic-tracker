/// The Settings page "files": Files and backups.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../theme/palettes.dart';
import '../../../core/models/enums.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../../export/data_file_screen.dart';
import '../../main_screens_screen.dart';
import '../../sync/sync_devices_screen.dart';

/// The Files and backups page of Settings.
List<Widget> settingsFilesPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final ThemeData theme = c.theme;
  final AppPalette palette = c.palette;
  final NumberFormat number = c.number;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: 'Backups',
      children: <Widget>[
        Text(
          'A backup is one file that holds your whole library and your '
          'settings. Fic Tracker checks every backup by opening it again.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        InfoRow(
          icon: Icons.schedule,
          label: a.lastBackupAt == null
              ? 'Last backup: never'
              : 'Last backup: ${DateFormat.yMMMd().add_Hm().format(a.lastBackupAt!)}',
        ),
        if (a.lastCheckOk != null)
          InfoRow(
            icon: a.lastCheckOk!
                ? Icons.check_circle_outline
                : Icons.error_outline,
            label: a.lastCheckOk!
                ? 'Last backup check: passed'
                : 'Last backup check: failed',
            color: a.lastCheckOk! ? null : theme.colorScheme.error,
          ),
        if (a.lastResult != null)
          InfoRow(
            key: const ValueKey<String>('backup-result'),
            icon: a.lastResultOk ? Icons.check_circle : Icons.error,
            label: a.lastResult!,
            color: a.lastResultOk ? null : theme.colorScheme.error,
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              key: const ValueKey<String>('backup-now'),
              onPressed: a.backupRunning ? null : a.backUpNow,
              icon: a.backupRunning
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_alt),
              label: Text(a.backupRunning ? 'Backing up...' : 'Back up now'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-backups'),
              onPressed: a.openBackups,
              icon: const Icon(Icons.restore),
              label: const Text('Restore a backup'),
            ),
          ],
        ),
        const Divider(height: 28),
        Text(
          'Scheduled backups',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<BackupFrequency>(
          key: const ValueKey<String>('backup-frequency'),
          initialValue: a.frequency,
          decoration: const InputDecoration(
            labelText: 'How often',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: BackupFrequency.values
              .map(
                (BackupFrequency value) => DropdownMenuItem<BackupFrequency>(
                  value: value,
                  child: Text(value.label),
                ),
              )
              .toList(),
          onChanged: a.setFrequency,
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Backups to keep: ${a.keepCount}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey<String>('keep-minus'),
              onPressed: a.keepCount > 1 ? () => a.changeKeepCount(-1) : null,
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: 'Keep fewer backups',
            ),
            IconButton(
              key: const ValueKey<String>('keep-plus'),
              onPressed: a.keepCount < 50 ? () => a.changeKeepCount(1) : null,
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Keep more backups',
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          a.usingDefaultFolder
              ? 'Folder: the app folder'
              : 'Folder: your chosen folder',
          style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
        ),
        Text(
          a.folderPath ?? 'Looking for the backup folder...',
          style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('choose-folder'),
              onPressed: a.chooseFolder,
              icon: const Icon(Icons.folder_open),
              label: const Text('Choose folder'),
            ),
            TextButton(
              key: const ValueKey<String>('default-folder'),
              onPressed: a.usingDefaultFolder ? null : a.useDefaultFolder,
              child: const Text('Use the app folder'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: 'Data',
      children: <Widget>[
        Text(
          'Sample data is invented test data: made-up fandoms, authors and '
          'fics. It is not your real AO3 bookmarks and it never goes near AO3.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        InfoRow(
          icon: Icons.local_library_outlined,
          label: a.loaded
              ? 'Fics in this library: ${number.format(a.libraryTotal)}'
              : 'Counting fics...',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton(
              key: const ValueKey<String>('add-sample-10'),
              onPressed: () => a.addSampleData(10),
              child: const Text('Add 10 fics'),
            ),
            OutlinedButton(
              key: const ValueKey<String>('add-sample-100'),
              onPressed: () => a.addSampleData(100),
              child: const Text('Add 100 fics'),
            ),
            OutlinedButton(
              key: const ValueKey<String>('add-sample-10000'),
              onPressed: () => a.addSampleData(10000),
              child: const Text('Add 10,000 fics (speed test)'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: 'Between my devices',
      children: <Widget>[
        const Text(
          'One .ficsync file carries your library to your other device. '
          'It merges, never replaces. It never holds your AO3 password, '
          'your AO3 session, a PIN or a folder path.',
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-sync-devices'),
              onPressed: () => SyncDevicesScreen.open(context),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: const Text('Export or import a sync file'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: 'Screens and data files',
      children: <Widget>[
        const Text(
          'The Dashboard, Currently Reading, WIP Tracker, TBR List, '
          'Reading Goals, Fandom and Tag Stats and Reading Bingo. '
          'Export your library to CSV or Excel, export a workbook for '
          'Google Sheets, or bring in a spreadsheet you already keep.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-main-screens'),
              onPressed: () => MainScreensScreen.open(context),
              icon: const Icon(Icons.dashboard_outlined, size: 18),
              label: const Text('Screens'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-data-files'),
              onPressed: () => DataFileScreen.open(context),
              icon: const Icon(Icons.table_chart_outlined, size: 18),
              label: const Text('Export or import a spreadsheet'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
