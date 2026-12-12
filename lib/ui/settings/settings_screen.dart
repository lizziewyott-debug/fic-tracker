/// Settings: appearance, backups and sample data.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/backup/backup_service.dart';
import '../../core/db/dao/settings_dao.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/seed/sample_data.dart';
import '../../theme/palettes.dart';
import '../downloads/downloads_screen.dart';
import '../reader/quotes_screen.dart';
import '../reading/reading_plan_screen.dart';
import 'ao3_screen.dart';
import 'backup_screen.dart';
import 'demo_screen.dart';
import 'theme_picker_screen.dart';
import 'updates_section.dart';
import '../help/help_screen.dart';
import 'about_screen.dart';
import 'health_check_screen.dart';
import 'language_screen.dart';
import 'profiles_screen.dart';
import 'theme_share_screen.dart';
import 'windows_extras_screen.dart';
import 'privacy_screen.dart';
import 'safety_screen.dart';
import '../sync/sync_devices_screen.dart';
import '../org/organize_screen.dart';
import '../looking/looking_back_screen.dart';
import '../looking/badges_screen.dart';
import '../looking/reading_calendar_screen.dart';
import '../export/data_file_screen.dart';
import '../looking/rec_card_screen.dart';
import '../looking/rereads_screen.dart';
import '../looking/word_replacements_screen.dart';
import '../looking/year_in_review_screen.dart';
import '../main_screens_screen.dart';
import '../series/series_screen.dart';
import '../duplicates/duplicates_screen.dart';
import '../notes/author_notes_screen.dart';
import '../tags/tag_rules_screen.dart';
import '../bulk/bulk_history_screen.dart';
import '../bulk/trash_screen.dart';
import '../reviews/reviews_screen.dart';
import '../search/search_screen.dart';
import '../share/shelf_import_screen.dart';
import '../taste/taste_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ThemeBrightnessMode _mode = ThemeBrightnessMode.system;
  DateTime? _lastBackupAt;
  bool? _lastCheckOk;
  BackupFrequency _frequency = BackupFrequency.off;

  /// The Settings page that is open, or null for the list of pages.
  _SettingsPage? _page;

  int _keepCount = 10;
  String? _folderPath;
  bool _usingDefaultFolder = true;
  bool _backupRunning = false;
  String? _lastResult;
  bool _lastResultOk = true;
  int _libraryTotal = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final String? lastBackupText =
        await scope.settingsDao.read(SettingsKeys.lastBackupAt);
    final int keep = await scope.backupService.keepCount();
    final BackupFrequency every = await scope.backupService.frequency();
    final Directory folder = await scope.backupService.resolveFolder();
    final int total = await scope.workDao.totalCount();
    if (!mounted) {
      return;
    }
    setState(() {
      _mode = scope.themes.mode;
      _lastBackupAt = lastBackupText == null
          ? null
          : DateTime.tryParse(lastBackupText)?.toLocal();
      _lastCheckOk = null;
      _frequency = every;
      _keepCount = keep;
      _folderPath = folder.path;
      _libraryTotal = total;
      _loaded = true;
      _usingDefaultFolder = !_isCustomFolder(scope, folder.path);
    });
    final bool? check =
        await scope.settingsDao.readBool(SettingsKeys.lastRestoreCheckOk);
    if (!mounted) {
      return;
    }
    setState(() => _lastCheckOk = check);
  }

  bool _isCustomFolder(AppScope scope, String path) {
    return p.normalize(path) !=
        p.normalize(scope.backupService.defaultFolder.path);
  }

  Future<void> _setMode(ThemeBrightnessMode mode) async {
    setState(() => _mode = mode);
    await AppScope.of(context).themes.setMode(mode);
  }

  Future<void> _backUpNow() async {
    if (_backupRunning) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _backupRunning = true;
      _lastResult = null;
    });
    try {
      final BackupInfo info =
          await scope.backupService.createBackup(note: 'Backup from Settings');
      if (!mounted) {
        return;
      }
      setState(() {
        _backupRunning = false;
        _lastBackupAt = info.createdAt;
        _lastCheckOk = info.isVerified;
        _lastResultOk = info.isVerified;
        _lastResult = info.isVerified
            ? 'Checked: OK'
            : 'Check failed: ${info.note ?? 'the backup did not open.'}';
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Backup made: ${info.fileName} (${_sizeLabel(info.sizeBytes)}). '
              '${info.isVerified ? 'It can be restored.' : 'It did not pass its check.'}',
            ),
          ),
        );
      }
    } on BackupException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _backupRunning = false;
        _lastResultOk = false;
        _lastResult = 'Backup failed: ${error.message}';
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _backupRunning = false;
        _lastResultOk = false;
        _lastResult = 'Backup failed: $error';
      });
    }
  }

  Future<void> _chooseFolder() async {
    final AppScope scope = AppScope.of(context);
    try {
      // getDirectoryPath still gives a real folder path on Windows and
      // Android. The newer pickDirectory returns a URI, which the backup code
      // cannot write to on Android, so the folder picker stays as it is until
      // stage 7 looks at Android storage properly.
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle: 'Where should backups be saved?',
      );
      if (chosen == null || !mounted) {
        return;
      }
      await scope.backupService.setSchedule(folder: chosen);
      if (!mounted) {
        return;
      }
      setState(() {
        _folderPath = chosen;
        _usingDefaultFolder = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The folder could not be chosen: $error')),
      );
    }
  }

  Future<void> _useDefaultFolder() async {
    final AppScope scope = AppScope.of(context);
    await scope.backupService.setSchedule(folder: '');
    final Directory folder = await scope.backupService.resolveFolder();
    if (!mounted) {
      return;
    }
    setState(() {
      _folderPath = folder.path;
      _usingDefaultFolder = true;
    });
  }

  Future<void> _setFrequency(BackupFrequency? value) async {
    if (value == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await scope.backupService.setSchedule(every: value);
    if (!mounted) {
      return;
    }
    setState(() => _frequency = value);
  }

  Future<void> _changeKeepCount(int delta) async {
    final int next = (_keepCount + delta).clamp(1, 50);
    if (next == _keepCount) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await scope.backupService.setSchedule(keep: next);
    if (!mounted) {
      return;
    }
    setState(() => _keepCount = next);
  }

  Future<void> _openThemePicker() async {
    final AppScope scope = AppScope.of(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const ThemePickerScreen(),
      ),
    );
    if (!mounted) {
      return;
    }
    // A theme may have changed inside the picker.
    await scope.themes.load();
    if (mounted) {
      setState(() => _mode = scope.themes.mode);
    }
  }

  Future<void> _openAo3() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const Ao3Screen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _openDownloads() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const DownloadsScreen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _openQuotes() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const QuotesScreen(),
      ),
    );
  }

  Future<void> _openBackups() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const BackupScreen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _addSampleData(int count) async {
    final AppScope scope = AppScope.of(context);
    if (count >= 10000) {
      final bool? go = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('Add 10,000 made-up fics?'),
          content: const Text(
            'This is a speed test. It adds 10,000 invented fics to the library. '
            'It takes a few seconds and makes a backup first.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Add 10,000'),
            ),
          ],
        ),
      );
      if (go != true || !mounted) {
        return;
      }
    }

    final int? added = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) =>
          _SampleDataDialog(scope: scope, count: count),
    );
    if (!mounted || added == null) {
      return;
    }
    final int total = await scope.workDao.totalCount();
    scope.libraryRevision.value++;
    if (!mounted) {
      return;
    }
    setState(() => _libraryTotal = total);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content:
            Text('Added $added made-up fics. The library now has $total fics.'),
      ),
    );
  }

  static String _sizeLabel(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    final AppPalette palette = scope.themes.paletteFor(theme.brightness);
    final NumberFormat number = NumberFormat.decimalPattern();
    final _SettingsPage? open = _page;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: open == null
              ? <Widget>[
                  ..._startHere(context, scope, theme, palette, number),
                  const SizedBox(height: 8),
                  Text('All settings', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'A few short pages. Every entry that was here before is '
                    'still here.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  for (final _SettingsPage page in _SettingsPage.values)
                    _PageTile(
                      key: ValueKey<String>('settings-page-${page.id}'),
                      page: page,
                      onTap: () => setState(() => _page = page),
                    ),
                ]
              : <Widget>[
                  _PageHeader(
                    page: open,
                    onBack: () => setState(() => _page = null),
                  ),
                  ..._sectionsOf(context, scope, theme, palette, number, open),
                ],
        ),
      ),
    );
  }

  /// The sections of one Settings page.
  List<Widget> _sectionsOf(
    BuildContext context,
    AppScope scope,
    ThemeData theme,
    AppPalette palette,
    NumberFormat number,
    _SettingsPage page,
  ) {
    switch (page) {
      case _SettingsPage.ao3:
        return _gridAo3(context, scope, theme, palette, number);
      case _SettingsPage.reading:
        return _gridReading(context, scope, theme, palette, number);
      case _SettingsPage.look:
        return _gridLook(context, scope, theme, palette, number);
      case _SettingsPage.files:
        return _gridFiles(context, scope, theme, palette, number);
      case _SettingsPage.help:
        return _gridHelp(context, scope, theme, palette, number);
      case _SettingsPage.mine:
        return _gridMine(context, scope, theme, palette, number);
      case _SettingsPage.organize:
        return _gridOrganize(context, scope, theme, palette, number);
    }
  }

  /// The first steps, kept at the top of Settings.
  List<Widget> _startHere(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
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
                OutlinedButton.icon(
                  key: const ValueKey<String>('quick-sign-in'),
                  onPressed: _openAo3,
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

  /// The Settings page "ao3".
  List<Widget> _gridAo3(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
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
              onPressed: _openAo3,
              icon: const Icon(Icons.cloud_sync_outlined),
              label: const Text('Open AO3 and sync'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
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

  /// The Settings page "reading".
  List<Widget> _gridReading(BuildContext context, AppScope scope,
          ThemeData theme, AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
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
                  onPressed: _openDownloads,
                  icon: const Icon(Icons.download_for_offline_outlined),
                  label: const Text('Downloads and reading'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-quotes'),
                  onPressed: _openQuotes,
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

  /// The Settings page "look".
  List<Widget> _gridLook(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
          title: 'Appearance',
          children: <Widget>[
            Text(
              'Pick how Fic Tracker looks. Each colour theme has a matching '
              'light and dark set.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                SegmentedButton<ThemeBrightnessMode>(
                  key: const ValueKey<String>('theme-mode'),
                  segments: const <ButtonSegment<ThemeBrightnessMode>>[
                    ButtonSegment<ThemeBrightnessMode>(
                      value: ThemeBrightnessMode.light,
                      label: Text('Light'),
                    ),
                    ButtonSegment<ThemeBrightnessMode>(
                      value: ThemeBrightnessMode.dark,
                      label: Text('Dark'),
                    ),
                    ButtonSegment<ThemeBrightnessMode>(
                      value: ThemeBrightnessMode.system,
                      label: Text('Follow system'),
                    ),
                  ],
                  selected: <ThemeBrightnessMode>{_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (Set<ThemeBrightnessMode> value) {
                    if (value.isNotEmpty) {
                      _setMode(value.first);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            MergeSemantics(
              child: InkWell(
                key: const ValueKey<String>('open-theme-picker'),
                onTap: _openThemePicker,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: Row(
                    children: <Widget>[
                      _SwatchRow(palettes: <AppPalette>[
                        AppPalette.lightPalettes.contains(_lightOf(scope))
                            ? _lightOf(scope)
                            : _lightOf(scope),
                        _darkOf(scope),
                      ]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Light theme: ${_lightOf(scope).name}',
                              style: theme.textTheme.bodyMedium,
                            ),
                            Text(
                              'Dark theme: ${_darkOf(scope).name}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: palette.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TextButton.icon(
                  onPressed: _openThemePicker,
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Choose a theme'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-theme-files'),
                  onPressed: () => ThemeShareScreen.open(context),
                  icon: const Icon(Icons.import_export, size: 18),
                  label: const Text('Theme files'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
      ];

  /// The Settings page "files".
  List<Widget> _gridFiles(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
          title: 'Backups',
          children: <Widget>[
            Text(
              'A backup is one file that holds your whole library and your '
              'settings. Fic Tracker checks every backup by opening it again.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            _InfoRow(
              icon: Icons.schedule,
              label: _lastBackupAt == null
                  ? 'Last backup: never'
                  : 'Last backup: ${DateFormat.yMMMd().add_Hm().format(_lastBackupAt!)}',
            ),
            if (_lastCheckOk != null)
              _InfoRow(
                icon: _lastCheckOk!
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
                label: _lastCheckOk!
                    ? 'Last backup check: passed'
                    : 'Last backup check: failed',
                color: _lastCheckOk! ? null : theme.colorScheme.error,
              ),
            if (_lastResult != null)
              _InfoRow(
                key: const ValueKey<String>('backup-result'),
                icon: _lastResultOk ? Icons.check_circle : Icons.error,
                label: _lastResult!,
                color: _lastResultOk ? null : theme.colorScheme.error,
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                FilledButton.icon(
                  key: const ValueKey<String>('backup-now'),
                  onPressed: _backupRunning ? null : _backUpNow,
                  icon: _backupRunning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_alt),
                  label: Text(_backupRunning ? 'Backing up...' : 'Back up now'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-backups'),
                  onPressed: _openBackups,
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
              initialValue: _frequency,
              decoration: const InputDecoration(
                labelText: 'How often',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: BackupFrequency.values
                  .map(
                    (BackupFrequency value) =>
                        DropdownMenuItem<BackupFrequency>(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(),
              onChanged: _setFrequency,
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Backups to keep: $_keepCount',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('keep-minus'),
                  onPressed: _keepCount > 1 ? () => _changeKeepCount(-1) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Keep fewer backups',
                ),
                IconButton(
                  key: const ValueKey<String>('keep-plus'),
                  onPressed: _keepCount < 50 ? () => _changeKeepCount(1) : null,
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Keep more backups',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _usingDefaultFolder
                  ? 'Folder: the app folder'
                  : 'Folder: your chosen folder',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
            ),
            Text(
              _folderPath ?? 'Looking for the backup folder...',
              style:
                  theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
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
                  onPressed: _chooseFolder,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Choose folder'),
                ),
                TextButton(
                  key: const ValueKey<String>('default-folder'),
                  onPressed: _usingDefaultFolder ? null : _useDefaultFolder,
                  child: const Text('Use the app folder'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Data',
          children: <Widget>[
            Text(
              'Sample data is invented test data: made-up fandoms, authors and '
              'fics. It is not your real AO3 bookmarks and it never goes near AO3.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            _InfoRow(
              icon: Icons.local_library_outlined,
              label: _loaded
                  ? 'Fics in this library: ${number.format(_libraryTotal)}'
                  : 'Counting fics...',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton(
                  key: const ValueKey<String>('add-sample-10'),
                  onPressed: () => _addSampleData(10),
                  child: const Text('Add 10 fics'),
                ),
                OutlinedButton(
                  key: const ValueKey<String>('add-sample-100'),
                  onPressed: () => _addSampleData(100),
                  child: const Text('Add 100 fics'),
                ),
                OutlinedButton(
                  key: const ValueKey<String>('add-sample-10000'),
                  onPressed: () => _addSampleData(10000),
                  child: const Text('Add 10,000 fics (speed test)'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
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
        _Section(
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

  /// The Settings page "help".
  List<Widget> _gridHelp(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
          title: 'Help and safety',
          children: <Widget>[
            const Text(
              'Short answers inside the app, what is kept on this device, a '
              'self-test, hiding fics, and what this app never does.',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-help'),
                  onPressed: () => HelpScreen.open(context),
                  icon: const Icon(Icons.help_outline, size: 18),
                  label: const Text('Help'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-privacy'),
                  onPressed: () => PrivacyScreen.open(context),
                  icon: const Icon(Icons.shield_outlined, size: 18),
                  label: const Text('Privacy'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-health-check'),
                  onPressed: () => HealthCheckScreen.open(context),
                  icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                  label: const Text('Health check'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-safety'),
                  onPressed: () => SafetyScreen.open(context),
                  icon: const Icon(Icons.visibility_off_outlined, size: 18),
                  label: const Text('Hiding and spoilers'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-about'),
                  onPressed: () => AboutScreen.open(context),
                  icon: const Icon(Icons.info_outline, size: 18),
                  label: const Text('About Fic Tracker'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (scope.updates != null)
          _Section(
            title: 'Updates',
            children: <Widget>[
              UpdatesSection(updates: scope.updates!),
            ],
          ),
        if (scope.updates != null) const SizedBox(height: 16),
        _Section(
          title: 'About',
          children: <Widget>[
            _InfoRow(
                icon: Icons.info_outline,
                label: 'Fic Tracker ${scope.appVersion}'),
            const _InfoRow(
              icon: Icons.lock_outline,
              label: 'Your library and settings stay on this device. Fic '
                  'Tracker reads AO3 only when you import or sync, one '
                  'request at a time, at least 5 seconds apart, and never '
                  'changes anything on AO3.',
            ),
            const _InfoRow(
              icon: Icons.favorite_border,
              label: 'Fic Tracker is unofficial and is not affiliated with AO3 '
                  'or the Organization for Transformative Works.',
            ),
          ],
        ),
      ];

  /// The Settings page "mine".
  List<Widget> _gridMine(BuildContext context, AppScope scope, ThemeData theme,
          AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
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

  /// The Settings page "organize".
  List<Widget> _gridOrganize(BuildContext context, AppScope scope,
          ThemeData theme, AppPalette palette, NumberFormat number) =>
      <Widget>[
        _Section(
          title: 'Organize and look back',
          children: <Widget>[
            const Text(
              'Shelves, a random pick, series, copies of the same fic, a '
              'clean-up list and blocked names. My taste shows what you '
              'rate high and low. Looking back has your reading calendar, '
              'rereads and the year in review.',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-organize'),
                  onPressed: () => OrganizeScreen.open(context),
                  icon: const Icon(Icons.shelves, size: 18),
                  label: const Text('Organize'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-looking-back'),
                  onPressed: () => LookingBackScreen.open(context),
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: const Text('Looking back'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-series'),
                  onPressed: () => SeriesScreen.open(context),
                  icon: const Icon(Icons.library_books_outlined, size: 18),
                  label: const Text('Series'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-duplicates'),
                  onPressed: () => DuplicatesScreen.open(context),
                  icon: const Icon(Icons.content_copy_outlined, size: 18),
                  label: const Text('Copies of a fic'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-tag-rules'),
                  onPressed: () => TagRulesScreen.open(context),
                  icon: const Icon(Icons.rule_outlined, size: 18),
                  label: const Text('Tag rules'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-reviews'),
                  onPressed: () => ReviewsScreen.open(context),
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: const Text('My reviews'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-taste'),
                  onPressed: () => TasteScreen.open(context),
                  icon: const Icon(Icons.favorite_outline, size: 18),
                  label: const Text('My taste'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-author-notes'),
                  onPressed: () => AuthorNotesScreen.open(context),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('Author notes'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-reading-calendar'),
                  onPressed: () => ReadingCalendarScreen.open(context),
                  icon: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: const Text('Reading calendar'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-year-review'),
                  onPressed: () => YearInReviewScreen.open(context),
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('Year in review'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-rec-cards'),
                  onPressed: () => RecCardScreen.open(context),
                  icon: const Icon(Icons.card_giftcard_outlined, size: 18),
                  label: const Text('Rec cards'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-rereads'),
                  onPressed: () => RereadsScreen.open(context),
                  icon: const Icon(Icons.repeat_outlined, size: 18),
                  label: const Text('Rereads'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-badges'),
                  onPressed: () => BadgesScreen.open(context),
                  icon: const Icon(Icons.military_tech_outlined, size: 18),
                  label: const Text('Streaks and badges'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-word-replacements'),
                  onPressed: () => WordReplacementsScreen.open(context),
                  icon: const Icon(Icons.find_replace_outlined, size: 18),
                  label: const Text('Word replacements'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-bulk-history'),
                  onPressed: () => BulkHistoryScreen.open(context),
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text('Recent bulk actions'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open-trash'),
                  onPressed: () => TrashScreen.open(context),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Trash'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
      ];

  AppPalette _lightOf(AppScope scope) => scope.themes.lightPalette;
  AppPalette _darkOf(AppScope scope) => scope.themes.darkPalette;
}

/// The short pages Settings is split into. One page holds the entries about
/// one part of the app, so nothing is hidden in a long list.
enum _SettingsPage {
  ao3(
    'ao3',
    'AO3 and sync',
    'Sign in, sync, and bring in your bookmarks, history and shelves.',
    Icons.cloud_sync_outlined,
  ),
  reading(
    'reading',
    'Reading and downloads',
    'Downloads, the storage view and your reading plans.',
    Icons.menu_book_outlined,
  ),
  look(
    'look',
    'Look and feel',
    'Light and dark themes, the colours, and theme files.',
    Icons.palette_outlined,
  ),
  files(
    'files',
    'Files and backups',
    'Backups, data files, spreadsheets, and sync between your devices.',
    Icons.folder_copy_outlined,
  ),
  help(
    'help',
    'Help and safety',
    'Help, privacy, the health check, hiding fics, updates and about.',
    Icons.help_outline,
  ),
  mine(
    'mine',
    'Just for me',
    'Language, profiles, the demo library and the Windows extras.',
    Icons.person_outline,
  ),
  organize(
    'organize',
    'Organize and look back',
    'Shelves, series, clean-up lists, stats, badges and the yearly review.',
    Icons.dashboard_customize_outlined,
  );

  const _SettingsPage(this.id, this.title, this.summary, this.icon);

  /// The key part, so a test can find the page.
  final String id;
  final String title;
  final String summary;
  final IconData icon;
}

/// One page of Settings, as a card on the first screen.
class _PageTile extends StatelessWidget {
  const _PageTile({super.key, required this.page, required this.onTap});

  final _SettingsPage page;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: Icon(page.icon),
        title: Text(page.title),
        subtitle: Text(page.summary, style: theme.textTheme.bodySmall),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

/// The way back from one Settings page, with the page name.
class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.page, required this.onBack});

  final _SettingsPage page;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: <Widget>[
          IconButton(
            key: const ValueKey<String>('settings-back'),
            onPressed: onBack,
            tooltip: 'Back to all settings',
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(page.title, style: theme.textTheme.titleLarge),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(
      {super.key, required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon,
              size: 18, color: color ?? theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwatchRow extends StatelessWidget {
  const _SwatchRow({required this.palettes});

  final List<AppPalette> palettes;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: palettes
          .map(
            (AppPalette palette) => Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                color: palette.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: palette.border),
              ),
              child: Center(
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: palette.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }
}

/// Adds made-up works with a progress bar, then closes itself.
class _SampleDataDialog extends StatefulWidget {
  const _SampleDataDialog({required this.scope, required this.count});

  final AppScope scope;
  final int count;

  @override
  State<_SampleDataDialog> createState() => _SampleDataDialogState();
}

class _SampleDataDialogState extends State<_SampleDataDialog> {
  int _added = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      // The rule for the whole app: a backup comes before any change to the
      // library, and this dialog tells the user it makes one.
      final BackupInfo backup = await widget.scope.backupService
          .createBackup(note: 'Before sample data');
      if (!backup.isVerified) {
        setState(() => _error =
            'The backup before the sample data did not pass its check, so '
                'nothing was added.');
        return;
      }
      if (!mounted) {
        return;
      }
      const int chunkSize = 500;
      final String stamp = DateTime.now().millisecondsSinceEpoch.toString();
      final List<Work> works = SampleData.generate(
        widget.count,
        randomSeed: 42 + widget.count,
      )
          .map((Work work) => work.copyWith(ao3Id: '${work.ao3Id}-$stamp'))
          .toList();

      for (int start = 0; start < works.length; start += chunkSize) {
        final int end = (start + chunkSize) > works.length
            ? works.length
            : start + chunkSize;
        await widget.scope.workDao.insertMany(works.sublist(start, end));
        if (!mounted) {
          return;
        }
        setState(() => _added = end);
      }
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(widget.count);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _error = 'The sample data could not be added: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final double progress =
        widget.count == 0 ? 0 : (_added / widget.count).clamp(0.0, 1.0);
    return AlertDialog(
      title: const Text('Adding made-up fics'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('$_added of ${widget.count}'),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: progress),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ],
      ),
    );
  }
}
