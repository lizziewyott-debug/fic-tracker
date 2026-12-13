/// Settings: a list of short pages, and the screen that owns their facts.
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
import 'ao3_screen.dart';
import 'backup_screen.dart';
import 'pages/settings_ao3_page.dart';
import 'pages/settings_files_page.dart';
import 'pages/settings_help_page.dart';
import 'pages/settings_look_page.dart';
import 'pages/settings_mine_page.dart';
import 'pages/settings_organize_page.dart';
import 'pages/settings_page_context.dart';
import 'pages/settings_reading_page.dart';
import 'pages/settings_start_here.dart';
import 'theme_picker_screen.dart';
import '../../core/i18n/strings.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    implements SettingsPageActions {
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

  @override
  Future<void> setMode(ThemeBrightnessMode mode) async {
    setState(() => _mode = mode);
    await AppScope.of(context).themes.setMode(mode);
  }

  @override
  Future<void> backUpNow() async {
    if (_backupRunning) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    setState(() {
      _backupRunning = true;
      _lastResult = null;
    });
    try {
      final BackupRun run = await scope.backupService.backUpEverywhere(
          note: tr('screen.settings.settings.screen.backup_from_settings'));
      final BackupInfo info = run.device;
      if (!mounted) {
        return;
      }
      final String places = run.places.isEmpty
          ? ''
          : tr(
              'screen.settings.settings.screen.value1_of_value2_other_places_got',
              <String, String>{
                  'value1':
                      '${run.places.where((BackupSavedTo p) => p.ok).length}',
                  'value2': '${run.places.length}'
                });
      setState(() {
        _backupRunning = false;
        _lastBackupAt = info.createdAt;
        _lastCheckOk = info.isVerified;
        _lastResultOk = info.isVerified && run.failed.isEmpty;
        _lastResult = info.isVerified
            ? tr(
                'screen.settings.settings.screen.checked_ok_saved_to_this_device',
                <String, String>{
                    'value1': DateFormat.Hm().format(info.createdAt),
                    'value2': places
                  })
            : tr(
                'screen.settings.backup.screen.check_failed_value1',
                <String, String>{
                    'value1': info.note ??
                        tr('screen.settings.settings.screen.the_backup_did_not_open')
                  });
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              info.isVerified
                  ? tr(
                      'screen.settings.settings.screen.backup_made_and_checked_saved_to',
                      <String, String>{
                          'value1': DateFormat.Hm().format(info.createdAt),
                          'value2': places
                        })
                  : tr(
                      'screen.settings.settings.screen.backup_made_but_the_check_failed',
                      <String, String>{
                          'value1': info.note ??
                              tr('screen.settings.settings.screen.the_backup_did_not_open')
                        }),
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
        _lastResult = tr('screen.settings.settings.screen.backup_failed_value1',
            <String, String>{'value1': error.message});
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _backupRunning = false;
        _lastResultOk = false;
        _lastResult = tr('screen.settings.settings.screen.backup_failed_value1',
            <String, String>{'value1': '$error'});
      });
    }
  }

  @override
  Future<void> chooseFolder() async {
    final AppScope scope = AppScope.of(context);
    try {
      // getDirectoryPath still gives a real folder path on Windows and
      // Android. The newer pickDirectory returns a URI, which the backup code
      // cannot write to on Android, so the folder picker stays as it is until
      // stage 7 looks at Android storage properly.
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle:
            tr('screen.settings.settings.screen.where_should_backups_be_saved'),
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
        SnackBar(
            content: Text(tr(
                'screen.downloads.folder.picker.the_folder_could_not_be_chosen',
                <String, String>{'value1': '$error'}))),
      );
    }
  }

  @override
  Future<void> useDefaultFolder() async {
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

  @override
  Future<void> setFrequency(BackupFrequency? value) async {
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

  @override
  Future<void> changeKeepCount(int delta) async {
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

  @override
  Future<void> openThemePicker() async {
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

  @override
  Future<void> openAo3() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const Ao3Screen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Future<void> openDownloads() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const DownloadsScreen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Future<void> openQuotes() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const QuotesScreen(),
      ),
    );
  }

  @override
  Future<void> openBackups() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const BackupScreen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  @override
  Future<void> addSampleData(int count) async {
    final AppScope scope = AppScope.of(context);
    if (count >= 10000) {
      final bool? go = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(
              tr('screen.settings.settings.screen.add_10_000_made_up_fics')),
          content: Text(
            tr('screen.settings.settings.screen.this_is_speed_test_it_adds'),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(tr('screen.settings.settings.screen.add_10_000')),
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
        content: Text(tr(
            'screen.settings.settings.screen.added_value1_made_up_fics_the',
            <String, String>{'value1': '$added', 'value2': '$total'})),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final _SettingsPage? open = _page;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: open == null
              ? <Widget>[
                  ..._startHere(),
                  const SizedBox(height: 8),
                  Text(tr('screen.settings.settings.screen.all_settings'),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    tr('screen.settings.settings.screen.few_short_pages_every_entry_that'),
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
                  ..._sectionsOf(open),
                ],
        ),
      ),
    );
  }

  /// The facts and the actions one page may use. Everything comes from the
  /// screen's own context, so no caller passes five values through.
  SettingsPageContext _pageContext(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final ThemeData theme = Theme.of(context);
    return SettingsPageContext(
      context: context,
      scope: scope,
      theme: theme,
      palette: scope.themes.paletteFor(theme.brightness),
      number: NumberFormat.decimalPattern(),
      actions: this,
    );
  }

  /// The sections of one Settings page.
  List<Widget> _sectionsOf(_SettingsPage page) {
    final SettingsPageContext c = _pageContext(context);
    switch (page) {
      case _SettingsPage.ao3:
        return settingsAo3Page(c);
      case _SettingsPage.reading:
        return settingsReadingPage(c);
      case _SettingsPage.look:
        return settingsLookPage(c);
      case _SettingsPage.files:
        return settingsFilesPage(c);
      case _SettingsPage.help:
        return settingsHelpPage(c);
      case _SettingsPage.mine:
        return settingsMinePage(c);
      case _SettingsPage.organize:
        return settingsOrganizePage(c);
    }
  }

  /// The first steps, kept at the top of Settings.
  List<Widget> _startHere() => settingsStartHere(_pageContext(context));

  // ---- What the pages may read. ----
  @override
  ThemeBrightnessMode get mode => _mode;

  @override
  AppPalette get lightPalette => AppScope.of(context).themes.lightPalette;

  @override
  AppPalette get darkPalette => AppScope.of(context).themes.darkPalette;

  @override
  DateTime? get lastBackupAt => _lastBackupAt;

  @override
  bool? get lastCheckOk => _lastCheckOk;

  @override
  bool get backupRunning => _backupRunning;

  @override
  String? get lastResult => _lastResult;

  @override
  bool get lastResultOk => _lastResultOk;

  @override
  BackupFrequency get frequency => _frequency;

  @override
  int get keepCount => _keepCount;

  @override
  bool get usingDefaultFolder => _usingDefaultFolder;

  @override
  String? get folderPath => _folderPath;

  @override
  int get libraryTotal => _libraryTotal;

  @override
  bool get loaded => _loaded;
}

/// The short pages Settings is split into. One page holds the entries about
/// one part of the app, so nothing is hidden in a long list.
enum _SettingsPage {
  ao3('ao3'),
  reading('reading'),
  look('look'),
  files('files'),
  help('help'),
  mine('mine'),
  organize('organize');

  const _SettingsPage(this.id);

  /// The key part, so a test can find the page.
  final String id;

  String get title => switch (this) {
        _SettingsPage.ao3 => tr('settings.ao3.title'),
        _SettingsPage.reading =>
          tr('screen.settings.settings.screen.reading_and_downloads'),
        _SettingsPage.look =>
          tr('screen.settings.settings.screen.look_and_feel'),
        _SettingsPage.files =>
          tr('screen.settings.settings.screen.files_and_backups'),
        _SettingsPage.help => tr('settings.help.title'),
        _SettingsPage.mine => tr('screen.settings.settings.screen.just_for_me'),
        _SettingsPage.organize => tr('settings.organize.title'),
      };

  String get summary => switch (this) {
        _SettingsPage.ao3 =>
          tr('screen.settings.settings.screen.sign_in_sync_and_bring_in'),
        _SettingsPage.reading => tr(
            'screen.settings.settings.screen.downloads_the_storage_view_and_your'),
        _SettingsPage.look => tr(
            'screen.settings.settings.screen.light_and_dark_themes_the_colours'),
        _SettingsPage.files => tr(
            'screen.settings.settings.screen.backups_data_files_spreadsheets_and_sync'),
        _SettingsPage.help => tr(
            'screen.settings.settings.screen.help_privacy_the_health_check_hiding'),
        _SettingsPage.mine => tr(
            'screen.settings.settings.screen.language_profiles_the_demo_library_and'),
        _SettingsPage.organize => tr(
            'screen.settings.settings.screen.shelves_series_clean_up_lists_stats'),
      };

  IconData get icon => switch (this) {
        _SettingsPage.ao3 => Icons.cloud_sync_outlined,
        _SettingsPage.reading => Icons.menu_book_outlined,
        _SettingsPage.look => Icons.palette_outlined,
        _SettingsPage.files => Icons.folder_copy_outlined,
        _SettingsPage.help => Icons.help_outline,
        _SettingsPage.mine => Icons.person_outline,
        _SettingsPage.organize => Icons.dashboard_customize_outlined,
      };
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
            tooltip: tr('screen.settings.settings.screen.back_to_all_settings'),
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
      final BackupInfo backup = await widget.scope.backupService.createBackup(
          note: tr('screen.settings.settings.screen.before_sample_data'));
      if (!backup.isVerified) {
        setState(() => _error = tr(
            'screen.settings.settings.screen.the_backup_before_the_sample_data'));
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
      setState(() => _error = tr(
          'screen.settings.settings.screen.the_sample_data_could_not_be',
          <String, String>{'value1': '$error'}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final double progress =
        widget.count == 0 ? 0 : (_added / widget.count).clamp(0.0, 1.0);
    return AlertDialog(
      title: Text(tr('screen.settings.settings.screen.adding_made_up_fics')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tr(
              'screen.reading.currently.reading.screen.value1_of_value2',
              <String, String>{
                'value1': '$_added',
                'value2': '${widget.count}'
              })),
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
              child: Text(tr('common.close')),
            ),
          ],
        ],
      ),
    );
  }
}
