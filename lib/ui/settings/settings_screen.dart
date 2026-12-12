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

  /// Builds the small set of facts and actions one page may use.
  SettingsPageContext _pageContext(
    BuildContext context,
    AppScope scope,
    ThemeData theme,
    AppPalette palette,
    NumberFormat number,
  ) =>
      SettingsPageContext(
        context: context,
        scope: scope,
        theme: theme,
        palette: palette,
        number: number,
        actions: this,
      );

  /// The sections of one Settings page.
  List<Widget> _sectionsOf(
    BuildContext context,
    AppScope scope,
    ThemeData theme,
    AppPalette palette,
    NumberFormat number,
    _SettingsPage page,
  ) {
    final SettingsPageContext c =
        _pageContext(context, scope, theme, palette, number);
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
  List<Widget> _startHere(
    BuildContext context,
    AppScope scope,
    ThemeData theme,
    AppPalette palette,
    NumberFormat number,
  ) =>
      settingsStartHere(_pageContext(context, scope, theme, palette, number));

  // ---- What the pages may ask for. ----
  @override
  void openAo3() => _openAo3();

  @override
  void openDownloads() => _openDownloads();

  @override
  void openQuotes() => _openQuotes();

  @override
  void openBackups() => _openBackups();

  @override
  void openThemePicker() => _openThemePicker();

  @override
  void addSampleData(int count) => _addSampleData(count);

  @override
  void setMode(ThemeBrightnessMode mode) => _setMode(mode);

  @override
  void backUpNow() => _backUpNow();

  @override
  void chooseFolder() => _chooseFolder();

  @override
  void useDefaultFolder() => _useDefaultFolder();

  @override
  void setFrequency(BackupFrequency? value) => _setFrequency(value);

  @override
  void changeKeepCount(int delta) => _changeKeepCount(delta);

  @override
  ThemeBrightnessMode get mode => _mode;

  @override
  AppPalette get lightPalette => _lightOf(AppScope.of(context));

  @override
  AppPalette get darkPalette => _darkOf(AppScope.of(context));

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
