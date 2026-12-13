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
import '../../../core/i18n/strings.dart';

/// The Files and backups page of Settings.
List<Widget> settingsFilesPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final ThemeData theme = c.theme;
  final AppPalette palette = c.palette;
  final NumberFormat number = c.number;
  final SettingsPageActions a = c.actions;
  return <Widget>[
    SettingsCard(
      title: tr('help.backups.topic'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.files.page.backup_is_one_file_that_holds'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 10),
        InfoRow(
          icon: Icons.schedule,
          label: a.lastBackupAt == null
              ? tr(
                  'screen.settings.pages.settings.files.page.last_backup_never')
              : tr(
                  'screen.settings.pages.settings.files.page.last_backup_value1',
                  <String, String>{
                      'value1':
                          DateFormat.yMMMd().add_Hm().format(a.lastBackupAt!)
                    }),
        ),
        if (a.lastCheckOk != null)
          InfoRow(
            icon: a.lastCheckOk!
                ? Icons.check_circle_outline
                : Icons.error_outline,
            label: a.lastCheckOk!
                ? tr(
                    'screen.settings.pages.settings.files.page.last_backup_check_passed')
                : tr(
                    'screen.settings.pages.settings.files.page.last_backup_check_failed'),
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
              label: Text(a.backupRunning
                  ? tr('screen.settings.pages.settings.files.page.backing_up')
                  : tr('settings.backups.now')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-backups'),
              onPressed: a.openBackups,
              icon: const Icon(Icons.restore),
              label: Text(tr('settings.backups.restore')),
            ),
          ],
        ),
        const Divider(height: 28),
        Text(
          tr('screen.settings.pages.settings.files.page.scheduled_backups'),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<BackupFrequency>(
          key: const ValueKey<String>('backup-frequency'),
          initialValue: a.frequency,
          decoration: InputDecoration(
            labelText:
                tr('screen.settings.pages.settings.files.page.how_often'),
            border: const OutlineInputBorder(),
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
                tr('screen.settings.pages.settings.files.page.backups_to_keep_value1',
                    <String, String>{'value1': '${a.keepCount}'}),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey<String>('keep-minus'),
              onPressed: a.keepCount > 1 ? () => a.changeKeepCount(-1) : null,
              icon: const Icon(Icons.remove_circle_outline),
              tooltip: tr(
                  'screen.settings.pages.settings.files.page.keep_fewer_backups'),
            ),
            IconButton(
              key: const ValueKey<String>('keep-plus'),
              onPressed: a.keepCount < 50 ? () => a.changeKeepCount(1) : null,
              icon: const Icon(Icons.add_circle_outline),
              tooltip: tr(
                  'screen.settings.pages.settings.files.page.keep_more_backups'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          a.usingDefaultFolder
              ? tr(
                  'screen.settings.pages.settings.files.page.folder_the_app_folder')
              : tr(
                  'screen.settings.pages.settings.files.page.folder_your_chosen_folder'),
          style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
        ),
        Text(
          a.folderPath ??
              tr('screen.settings.pages.settings.files.page.looking_for_the_backup_folder'),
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
              label: Text(tr('settings.backups.folder')),
            ),
            TextButton(
              key: const ValueKey<String>('default-folder'),
              onPressed: a.usingDefaultFolder ? null : a.useDefaultFolder,
              child: Text(tr(
                  'screen.settings.pages.settings.files.page.use_the_app_folder')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: tr('settings.data.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.files.page.sample_data_is_invented_test_data'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 8),
        InfoRow(
          icon: Icons.local_library_outlined,
          label: a.loaded
              ? tr(
                  'screen.settings.pages.settings.files.page.fics_in_this_library_value1',
                  <String, String>{'value1': number.format(a.libraryTotal)})
              : tr('screen.settings.pages.settings.files.page.counting_fics'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton(
              key: const ValueKey<String>('add-sample-10'),
              onPressed: () => a.addSampleData(10),
              child: Text(
                  tr('screen.settings.pages.settings.files.page.add_10_fics')),
            ),
            OutlinedButton(
              key: const ValueKey<String>('add-sample-100'),
              onPressed: () => a.addSampleData(100),
              child: Text(
                  tr('screen.settings.pages.settings.files.page.add_100_fics')),
            ),
            OutlinedButton(
              key: const ValueKey<String>('add-sample-10000'),
              onPressed: () => a.addSampleData(10000),
              child: Text(tr(
                  'screen.settings.pages.settings.files.page.add_10_000_fics_speed_test')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: tr('settings.devices.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.files.page.one_ficsync_file_carries_your_library'),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-sync-devices'),
              onPressed: () => SyncDevicesScreen.open(context),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: Text(tr('settings.devices.open')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    SettingsCard(
      title: tr('settings.screens.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.files.page.the_dashboard_currently_reading_wip_tracker'),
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
              label: Text(tr('settings.screens.open')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-data-files'),
              onPressed: () => DataFileScreen.open(context),
              icon: const Icon(Icons.table_chart_outlined, size: 18),
              label: Text(tr('settings.screens.spreadsheet')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
  ];
}
