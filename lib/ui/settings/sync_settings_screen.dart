/// Sync settings: four simple controls, and every old setting under Advanced.
///
/// Simple covers what most people change: automatic sync, how often, automatic
/// downloads, and "Only on Wi-Fi" on Android (which sets both sync and download
/// Wi-Fi rules). Advanced keeps every older switch and the manual tools.
library;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/diagnose/ao3_sample_service.dart';
import '../../core/downloads/download_models.dart';
import '../../core/i18n/strings.dart';
import '../../core/sync/page_import_position.dart';
import '../../core/sync/sync_models.dart';
import '../../core/sync/sync_service.dart';
import '../common/ao3_check_overlay.dart';
import '../library/gone_check_screen.dart';
import 'backup_screen.dart';
import 'import_pages_widgets.dart';
import 'page_import_screen.dart';
import 'saved_pages_screen.dart';
import '../sync/sync_report_screen.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  bool _loaded = false;
  bool _advanced = false;
  SyncSettings _sync = const SyncSettings();
  DownloadSettings _download = const DownloadSettings();
  ImportPosition? _position;
  int _libraryCount = 0;

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) {
      return;
    }
    _loaded = true;
    final AppScope scope = AppScope.of(context);
    _sync = scope.syncService?.settings ?? const SyncSettings();
    _download = scope.downloads.settings;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadImportState());
  }

  Future<void> _loadImportState() async {
    if (!mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      return;
    }
    ImportPosition? position;
    int count = 0;
    try {
      position = await sync.refreshImportPosition();
      count = (await scope.workDao.all()).length;
    } on Object {
      position = null;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _position = position;
      _libraryCount = count;
    });
  }

  Future<void> _saveSync(SyncSettings next) async {
    setState(() => _sync = next);
    final AppScope scope = AppScope.of(context);
    final SyncService? service = scope.syncService;
    if (service != null) {
      await service.saveSettings(next);
    } else {
      await scope.settingsDao.write(SyncService.settingsKey, next.encode());
    }
  }

  Future<void> _saveDownloads(DownloadSettings next) async {
    setState(() => _download = next);
    await AppScope.of(context).downloads.saveSettings(next);
  }

  Future<void> _run(Future<SyncOutcome> Function() action) async {
    final SyncOutcome outcome = await action();
    if (!mounted) {
      return;
    }
    final String text;
    if (outcome.error != null) {
      text = outcome.error!;
    } else if (outcome.needsSignIn) {
      text = tr('shell.sync.signed_in_needed');
    } else {
      text = outcome.summary;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    await _loadImportState();
  }

  Widget _importProgressPanel(SyncService? sync, bool off) {
    if (_position == null || !_position!.started) {
      return const SizedBox.shrink();
    }
    return ImportProgressPanel(
      position: _position,
      libraryCount: _libraryCount,
      pagesPerImport: _sync.pagesPerImport,
      busy: off || (sync?.isRunning ?? false),
      keyPrefix: 'sync',
      onImportNext: () async {
        if (sync == null) return;
        await _run(() => sync.importNextPages());
      },
      onImportAllRemaining: () async {
        if (sync == null) return;
        await _run(() => sync.importAllRemaining());
      },
      onStartOver: () async {
        if (sync == null) return;
        await _run(() => sync.startImportOver());
      },
      onJump: (int page) async {
        if (sync == null) return;
        await _run(() => sync.jumpImportToPage(page));
      },
    );
  }

  Future<void> _saveSample() async {
    final AppScope scope = AppScope.of(context);
    final SyncService? sync = scope.syncService;
    if (sync == null) {
      return;
    }
    final String? username = await sync.signedInUsername();
    final Ao3SampleService service = Ao3SampleService(
      source: sync.source,
      folder: Ao3SampleService.folderIn(scope.rootFolder),
      username: username,
    );
    final Ao3SampleOutcome outcome = await service.captureBookmarks();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(outcome.saved
          ? tr('sync.settings.sample_saved')
          : (outcome.problem ?? tr('sync.settings.sample_failed'))),
    ));
  }

  String get _downloadChoice {
    if (_download.autoDownloadNew && _download.autoDownloadUpdated) {
      return 'both';
    }
    if (_download.autoDownloadUpdated) {
      return 'updated';
    }
    if (_download.autoDownloadNew) {
      return 'new';
    }
    return 'off';
  }

  Future<void> _setDownloadChoice(String? value) async {
    if (value == null) {
      return;
    }
    await _saveDownloads(_download.copyWith(
      autoDownloadNew: value == 'new' || value == 'both',
      autoDownloadUpdated: value == 'updated' || value == 'both',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final bool off = scope.demoMode || scope.safeMode;
    final SyncService? sync = scope.syncService;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('sync.settings.title')),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('sync-settings-advanced-toggle'),
            onPressed: () => setState(() => _advanced = !_advanced),
            child: Text(tr(_advanced
                ? 'sync.settings.simple_tab'
                : 'sync.settings.advanced_tab')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          SegmentedButton<bool>(
            segments: <ButtonSegment<bool>>[
              ButtonSegment<bool>(
                value: false,
                label: Text(tr('sync.settings.simple_tab')),
                icon: const Icon(Icons.tune),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text(tr('sync.settings.advanced_tab')),
                icon: const Icon(Icons.settings_suggest_outlined),
              ),
            ],
            selected: <bool>{_advanced},
            onSelectionChanged: (Set<bool> value) =>
                setState(() => _advanced = value.first),
          ),
          const SizedBox(height: 12),
          if (!_advanced)
            ..._simpleRows()
          else
            ..._advancedRows(scope, sync, off),
        ],
      ),
    );
  }

  List<Widget> _simpleRows() {
    final AppScope scope = AppScope.of(context);
    final SyncService? sync = scope.syncService;
    final bool off = scope.demoMode || scope.safeMode;
    final String hoursText =
        _sync.everyHours == 0 ? '0' : '${_sync.everyHours}';
    const List<int> choices = <int>[24, 12, 6, 1];
    final int hours =
        choices.contains(_sync.everyHours) ? _sync.everyHours : 24;
    return <Widget>[
      SwitchListTile(
        key: const ValueKey<String>('simple-auto-sync'),
        title: Text(tr('sync.settings.auto_sync')),
        subtitle: Text(tr('sync.settings.auto_sync_help')),
        value: _sync.background,
        onChanged: (bool value) => _saveSync(_sync.copyWith(background: value)),
      ),
      ListTile(
        title: Text(tr('sync.settings.how_often')),
        subtitle: Text(tr('sync.settings.how_often_help')),
        trailing: DropdownButton<int>(
          key: const ValueKey<String>('simple-every'),
          value: hours,
          onChanged: (int? value) {
            if (value != null) {
              _saveSync(_sync.copyWith(everyHours: value));
            }
          },
          items: <DropdownMenuItem<int>>[
            for (final int h in choices)
              DropdownMenuItem<int>(
                value: h,
                child: Text(tr('sync.settings.hours', <String, String>{
                  'value1': '$h',
                })),
              ),
          ],
        ),
      ),
      ListTile(
        title: Text(tr('sync.settings.download_new_updates')),
        subtitle: Text(tr('sync.settings.download_new_updates_help')),
        trailing: DropdownButton<String>(
          key: const ValueKey<String>('simple-downloads'),
          value: _downloadChoice,
          onChanged: _setDownloadChoice,
          items: <DropdownMenuItem<String>>[
            DropdownMenuItem<String>(
                value: 'off', child: Text(tr('sync.settings.download_off'))),
            DropdownMenuItem<String>(
                value: 'new', child: Text(tr('sync.settings.download_new'))),
            DropdownMenuItem<String>(
                value: 'updated',
                child: Text(tr('sync.settings.download_updated'))),
            DropdownMenuItem<String>(
                value: 'both', child: Text(tr('sync.settings.download_both'))),
          ],
        ),
      ),
      const Divider(),
      PagesPerImportControl(
        settings: _sync,
        onChanged: _saveSync,
        keyPrefix: 'sync',
        position: _position,
      ),
      _importProgressPanel(sync, off),
      if (_isAndroid)
        SwitchListTile(
          key: const ValueKey<String>('simple-wifi'),
          title: Text(tr('sync.settings.wifi_only')),
          subtitle: Text(tr('sync.settings.wifi_only_help')),
          value: _sync.wifiOnly || _download.wifiOnly,
          onChanged: (bool value) async {
            await _saveSync(_sync.copyWith(wifiOnly: value));
            await _saveDownloads(_download.copyWith(wifiOnly: value));
          },
        ),
      const SizedBox(height: 8),
      Text(
        tr('sync.settings.simple_note_hours_still_apply', <String, String>{
          'value1': hoursText,
        }),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }

  List<Widget> _advancedRows(AppScope scope, SyncService? sync, bool off) {
    final int hours = _sync.everyHours;
    const List<int> choices = <int>[24, 12, 6, 1];
    final int safeHours = choices.contains(hours) ? hours : 24;
    return <Widget>[
      Text(tr('sync.settings.advanced_title'),
          style: Theme.of(context).textTheme.titleMedium),
      SwitchListTile(
        key: const ValueKey<String>('adv-sync-on-open'),
        title: Text(tr('screen.settings.ao3.screen.sync_when_the_app_opens')),
        value: _sync.syncOnOpen,
        onChanged: (bool value) => _saveSync(_sync.copyWith(syncOnOpen: value)),
      ),
      ListTile(
        title: Text(tr('sync.settings.how_often')),
        trailing: DropdownButton<int>(
          key: const ValueKey<String>('adv-every'),
          value: safeHours,
          onChanged: (int? value) {
            if (value != null) {
              _saveSync(_sync.copyWith(everyHours: value));
            }
          },
          items: <DropdownMenuItem<int>>[
            for (final int h in choices)
              DropdownMenuItem<int>(
                value: h,
                child: Text(tr('sync.settings.hours', <String, String>{
                  'value1': '$h',
                })),
              ),
          ],
        ),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-wifi-only'),
        title: Text(tr('sync.settings.wifi_only')),
        value: _sync.wifiOnly,
        onChanged: (bool value) async {
          await _saveSync(_sync.copyWith(wifiOnly: value));
          if (_isAndroid) {
            await _saveDownloads(_download.copyWith(wifiOnly: value));
          }
        },
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-background'),
        title:
            Text(tr('screen.settings.ao3.screen.sync_while_the_app_is_open')),
        value: _sync.background,
        onChanged: (bool value) => _saveSync(_sync.copyWith(background: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-notices'),
        title: Text(
            tr('screen.settings.ao3.screen.new_chapters_on_fics_that_are')),
        value: _sync.notices,
        onChanged: (bool value) => _saveSync(_sync.copyWith(notices: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-import-history'),
        title: Text(tr('screen.settings.ao3.screen.read_my_ao3_history')),
        value: _sync.importHistory,
        onChanged: (bool value) =>
            _saveSync(_sync.copyWith(importHistory: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-marked-later'),
        title:
            Text(tr('screen.settings.ao3.screen.put_marked_for_later_in_to')),
        value: _sync.importMarkedForLater,
        onChanged: (bool value) =>
            _saveSync(_sync.copyWith(importMarkedForLater: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-followed-authors'),
        title:
            Text(tr('screen.settings.ao3.screen.look_for_new_fics_by_authors')),
        value: _sync.checkFollowedAuthors,
        onChanged: (bool value) =>
            _saveSync(_sync.copyWith(checkFollowedAuthors: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-weekly-full'),
        title: Text(tr('sync.settings.weekly_full')),
        subtitle: Text(tr('sync.settings.weekly_full_help')),
        value: _sync.weeklyFull,
        onChanged: (bool value) => _saveSync(_sync.copyWith(weeklyFull: value)),
      ),
      const Divider(),
      Text(tr('sync.settings.downloads_title'),
          style: Theme.of(context).textTheme.titleMedium),
      SwitchListTile(
        key: const ValueKey<String>('adv-auto-new'),
        title: Text(tr('sync.settings.download_new')),
        value: _download.autoDownloadNew,
        onChanged: (bool value) =>
            _saveDownloads(_download.copyWith(autoDownloadNew: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-auto-updated'),
        title: Text(tr('sync.settings.download_updated')),
        value: _download.autoDownloadUpdated,
        onChanged: (bool value) =>
            _saveDownloads(_download.copyWith(autoDownloadUpdated: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-skip-current'),
        title: Text(tr('sync.settings.skip_current')),
        value: _download.skipCurrent,
        onChanged: (bool value) =>
            _saveDownloads(_download.copyWith(skipCurrent: value)),
      ),
      SwitchListTile(
        key: const ValueKey<String>('adv-offline-queue'),
        title: Text(tr('sync.settings.offline_queue')),
        value: _download.offlineQueueOn,
        onChanged: (bool value) =>
            _saveDownloads(_download.copyWith(offlineQueueOn: value)),
      ),
      ListTile(
        title: Text(tr('sync.settings.offline_queue_count')),
        trailing: DropdownButton<int>(
          key: const ValueKey<String>('adv-offline-count'),
          value: _download.offlineQueueCount,
          onChanged: (int? value) {
            if (value != null) {
              _saveDownloads(_download.copyWith(offlineQueueCount: value));
            }
          },
          items: <DropdownMenuItem<int>>[
            for (final int count in <int>[1, 3, 5, 10])
              DropdownMenuItem<int>(
                value: count,
                child: Text(tr('sync.settings.stories', <String, String>{
                  'value1': '$count',
                })),
              ),
          ],
        ),
      ),
      const Divider(),
      PagesPerImportControl(
        settings: _sync,
        onChanged: _saveSync,
        keyPrefix: 'sync',
        position: _position,
      ),
      _importProgressPanel(sync, off),
      const Divider(),
      Text(tr('sync.settings.more_tools'),
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-import-all'),
            onPressed:
                sync == null || off ? null : () => _run(() => sync.importAll()),
            icon: const Icon(Icons.download_outlined),
            label: Text(tr('sync.settings.tool_import_all')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-full'),
            onPressed: sync == null || off
                ? null
                : () => _run(() => sync.syncNow(full: true)),
            icon: const Icon(Icons.sync_alt),
            label: Text(tr('shell.sync.full')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-history-now'),
            onPressed:
                sync == null || off ? null : () => _run(sync.importHistory),
            icon: const Icon(Icons.history),
            label: Text(tr('sync.settings.tool_history')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-authors-now'),
            onPressed: sync == null || off
                ? null
                : () => _run(sync.checkFollowedAuthors),
            icon: const Icon(Icons.people_outline),
            label: Text(tr('sync.settings.tool_authors')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-gone'),
            onPressed: off ? null : () => GoneCheckScreen.open(context),
            icon: const Icon(Icons.search_off),
            label: Text(tr('sync.settings.tool_gone')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-page-import'),
            onPressed: off ? null : () => PageImportScreen.open(context),
            icon: const Icon(Icons.article_outlined),
            label: Text(tr('sync.settings.tool_page_by_page')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-saved-pages'),
            onPressed: off ? null : () => SavedPagesScreen.open(context),
            icon: const Icon(Icons.folder_open),
            label: Text(tr('sync.settings.tool_saved_pages')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-report'),
            onPressed: () => SyncReportScreen.open(context),
            icon: const Icon(Icons.receipt_long_outlined),
            label: Text(tr('shell.sync.report')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-check'),
            onPressed: off ? null : () => _checkNow(scope),
            icon: const Icon(Icons.verified_user_outlined),
            label: Text(tr('sync.settings.tool_check')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-sample'),
            onPressed: sync == null || off ? null : _saveSample,
            icon: const Icon(Icons.science_outlined),
            label: Text(tr('sync.settings.tool_sample')),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('sync-more-backups'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (BuildContext _) => const BackupScreen(),
              ),
            ),
            icon: const Icon(Icons.backup_outlined),
            label: Text(tr('shell.sync.backups')),
          ),
        ],
      ),
    ];
  }

  Future<void> _checkNow(AppScope scope) async {
    if (Ao3CheckBrowser().supported) {
      await Ao3Check.open();
    } else {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('shell.sync.sign_in_unavailable'))),
      );
    }
  }
}
