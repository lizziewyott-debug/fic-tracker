/// Downloads: my choices, the queue, my files, an e-reader and what changed.
///
/// Everything here is off until I turn it on, and the only thing that removes a
/// file is my own confirmed choice in the storage manager.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/downloads/download_models.dart';
import '../../core/downloads/download_queue.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_models.dart';
import '../common/status_chip.dart';
import 'folder_picker.dart';
import 'mass_download_screen.dart';
import 'storage_screen.dart';
import '../../core/i18n/strings.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  DownloadSettings _settings = const DownloadSettings();
  DownloadJob? _job;
  List<DownloadJobItem> _failures = const <DownloadJobItem>[];
  List<DownloadCheck> _checks = const <DownloadCheck>[];
  List<Notice> _notices = const <Notice>[];
  int _totalBytes = 0;
  int _fileCount = 0;
  int _oldCopies = 0;
  bool _loaded = false;
  bool _busy = false;
  DownloadQueue? _queue;
  String? _message;
  Timer? _refreshTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final DownloadQueue queue = AppScope.of(context).downloadQueue;
    if (_queue != queue) {
      _queue?.removeListener(_onQueueChanged);
      _queue = queue..addListener(_onQueueChanged);
    }
    if (!_loaded) {
      _load();
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _queue?.removeListener(_onQueueChanged);
    super.dispose();
  }

  void _onQueueChanged() {
    if (!mounted) {
      return;
    }
    _refreshJob();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final DownloadSettings settings = scope.downloads.settings;
    final StorageSummary storage = await scope.downloads.storage();
    final DownloadJob? job = await scope.downloadQueue.latestJob();
    final List<DownloadJobItem> failures = job?.id == null
        ? const <DownloadJobItem>[]
        : await scope.downloadQueue.failures(job!.id!);
    final List<Notice> notices =
        await scope.syncService?.notices() ?? const <Notice>[];
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = settings;
      _totalBytes = storage.totalBytes;
      _fileCount = storage.fileCount;
      _oldCopies = storage.oldCopyCount;
      _job = job;
      _failures = failures;
      _notices = notices
          .where((Notice n) =>
              n.kind == NoticeKind.chapterEdited ||
              n.kind == NoticeKind.chapterRemoved)
          .toList();
      _loaded = true;
    });
  }

  Future<void> _refreshJob() async {
    final AppScope scope = AppScope.of(context);
    final DownloadJob? job = await scope.downloadQueue.latestJob();
    final List<DownloadJobItem> failures = job?.id == null
        ? const <DownloadJobItem>[]
        : await scope.downloadQueue.failures(job!.id!);
    if (!mounted) {
      return;
    }
    setState(() {
      _job = job;
      _failures = failures;
    });
    if (job != null && !job.state.isOpen) {
      // The run is over: stop looking, and read the last numbers once more.
      _refreshTimer?.cancel();
      await _load();
    }
  }

  Future<void> _save(DownloadSettings next) async {
    final AppScope scope = AppScope.of(context);
    await scope.downloads.saveSettings(next);
    if (!mounted) {
      return;
    }
    setState(() => _settings = next);
  }

  Future<void> _toggleFormat(DownloadFormat format) async {
    final List<DownloadFormat> next =
        List<DownloadFormat>.of(_settings.formats);
    if (next.contains(format)) {
      if (next.length == 1) {
        _say(tr(
            'screen.downloads.downloads.screen.keep_at_least_one_file_type'));
        return;
      }
      next.remove(format);
    } else {
      next.add(format);
    }
    next.sort(
        (DownloadFormat a, DownloadFormat b) => a.index.compareTo(b.index));
    await _save(_settings.copyWith(formats: next));
  }

  Future<void> _chooseFolder() async {
    final String? chosen = await pickWritableFolder(
      context,
      title: tr(
          'screen.downloads.downloads.screen.where_should_downloaded_files_go'),
      refusal: tr(
          'screen.downloads.downloads.screen.fic_tracker_cannot_write_in_that'),
    );
    if (chosen == null || !mounted) {
      return;
    }
    await _save(_settings.copyWith(folder: chosen));
    _say(tr('screen.downloads.downloads.screen.downloads_now_go_to_value1',
        <String, String>{'value1': chosen}));
  }

  void _say(String message) {
    if (!mounted) {
      return;
    }
    setState(() => _message = message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openMassDownload() async {
    final bool? started = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => const MassDownloadScreen(),
      ),
    );
    if (!mounted) {
      return;
    }
    await _load();
    if (started == true) {
      _startQueueRefresh();
    }
  }

  void _startQueueRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 2), (Timer timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      await _refreshJob();
    });
  }

  Future<void> _openStorage() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const StorageScreen(),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _checkFiles() async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    final List<DownloadCheck> checks = await scope.downloads.checkFiles();
    if (!mounted) {
      return;
    }
    setState(() {
      _checks = checks;
      _busy = false;
    });
    final int missing =
        checks.where((DownloadCheck c) => c.state == FileState.missing).length;
    final int outdated =
        checks.where((DownloadCheck c) => c.state == FileState.outdated).length;
    _say(missing == 0 && outdated == 0
        ? tr('screen.downloads.downloads.screen.all_value1_files_are_there_and',
            <String, String>{'value1': '${checks.length}'})
        : tr(
            'screen.downloads.downloads.screen.value1_missing_value2_outdated_see_the',
            <String, String>{'value1': '$missing', 'value2': '$outdated'}));
  }

  Future<void> _queueOfflineNext() async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    final List<Work> works =
        await scope.downloads.offlineQueueWorks(_settings.offlineQueueCount);
    if (!mounted) {
      return;
    }
    if (works.isEmpty) {
      setState(() => _busy = false);
      _say(tr(
          'screen.downloads.downloads.screen.nothing_to_keep_offline_your_to'));
      return;
    }
    final int jobId = await scope.downloadQueue.createJob(
      works: works,
      formats: _settings.formats,
      kind: DownloadSource.offlineQueue,
    );
    setState(() => _busy = false);
    _startQueueRefresh();
    await scope.downloadQueue.start(jobId);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _sendToEreader() async {
    final _EreaderChoice? choice = await showDialog<_EreaderChoice>(
      context: context,
      builder: (BuildContext context) => const _EreaderDialog(),
    );
    if (choice == null || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final DownloadRecord? record =
        await scope.downloadStore.currentFor(choice.workId);
    if (record == null) {
      _say(tr(
          'screen.downloads.downloads.screen.download_this_fic_first_then_copy',
          <String, String>{'value1': choice.target.name}));
      return;
    }
    setState(() => _busy = true);
    final String result = await scope.downloads
        .sendToEreader(choice.work, choice.target, choice.folder);
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    _say(result);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('settings.downloads.open')),
        actions: <Widget>[
          IconButton(
            tooltip: tr(
                'screen.downloads.downloads.screen.choose_files_for_the_queue'),
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: _openMassDownload,
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              _card(
                theme,
                tr('screen.downloads.downloads.screen.what_to_save'),
                <Widget>[
                  Text(
                    tr('screen.downloads.downloads.screen.ao3_offers_its_own_epub_pdf'),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final DownloadFormat format in kDownloadFormats)
                        FilterChip(
                          label: Text(format.label),
                          selected: _settings.formats.contains(format),
                          onSelected: (bool _) => _toggleFormat(format),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr('screen.downloads.downloads.screen.your_choices_are_remembered_for_the'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('screen.downloads.downloads.screen.folder')),
                    subtitle: Text(
                      _settings.folder.trim().isEmpty
                          ? tr(
                              'screen.downloads.downloads.screen.the_app_own_downloads_folder')
                          : _settings.folder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      key: const ValueKey<String>('downloads-choose-folder'),
                      onPressed: _chooseFolder,
                      child:
                          Text(tr('screen.downloads.downloads.screen.choose')),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(
                        'screen.downloads.downloads.screen.skip_files_that_are_already_up')),
                    subtitle: Text(
                      tr('screen.downloads.downloads.screen.newer_copy_is_saved_as_new'),
                    ),
                    value: _settings.skipCurrent,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(skipCurrent: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(
                        'screen.downloads.downloads.screen.only_download_on_wi_fi')),
                    value: _settings.wifiOnly,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(wifiOnly: value)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _card(
                theme,
                tr('screen.downloads.downloads.screen.automatic_downloads'),
                <Widget>[
                  Text(
                    tr('screen.downloads.downloads.screen.both_are_off_until_you_turn'),
                    style: theme.textTheme.bodySmall,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(
                        'screen.downloads.downloads.screen.save_new_bookmarks')),
                    subtitle: Text(tr(
                        'screen.downloads.downloads.screen.after_sync_finds_new_bookmark')),
                    value: _settings.autoDownloadNew,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(autoDownloadNew: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(
                        'screen.downloads.downloads.screen.save_updated_fics_again')),
                    subtitle: Text(
                      tr('screen.downloads.downloads.screen.when_fic_gains_chapters_the_older'),
                    ),
                    value: _settings.autoDownloadUpdated,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(autoDownloadUpdated: value)),
                  ),
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(
                        'screen.downloads.downloads.screen.keep_my_next_to_be_read')),
                    subtitle: Text(
                      tr('screen.downloads.downloads.screen.fills_this_list_when_you_open'),
                    ),
                    value: _settings.offlineQueueOn,
                    onChanged: (bool value) {
                      _save(_settings.copyWith(offlineQueueOn: value));
                      if (value) {
                        _queueOfflineNext();
                      }
                    },
                  ),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          tr(
                              'screen.downloads.downloads.screen.how_many_stories_value1',
                              <String, String>{
                                'value1': '${_settings.offlineQueueCount}'
                              }),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: tr(
                            'screen.downloads.downloads.screen.fewer_stories'),
                        onPressed: _settings.offlineQueueCount <= 1
                            ? null
                            : () => _save(_settings.copyWith(
                                offlineQueueCount:
                                    _settings.offlineQueueCount - 1)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      IconButton(
                        tooltip: tr(
                            'screen.downloads.downloads.screen.more_stories'),
                        onPressed: _settings.offlineQueueCount >= 20
                            ? null
                            : () => _save(_settings.copyWith(
                                offlineQueueCount:
                                    _settings.offlineQueueCount + 1)),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _queueOfflineNext,
                        child: Text(
                            tr('screen.downloads.downloads.screen.fill_now')),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _queueCard(theme),
              const SizedBox(height: 12),
              _card(
                theme,
                tr('screen.downloads.downloads.screen.my_files'),
                <Widget>[
                  Text(
                    tr(
                        'screen.downloads.downloads.screen.value1_files_use_value2_value3_are',
                        <String, String>{
                          'value1': '$_fileCount',
                          'value2': sizeLabel(_totalBytes),
                          'value3': '$_oldCopies'
                        }),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_checks.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        tr(
                            'screen.downloads.downloads.screen.last_check_value1_missing_value2_outdated',
                            <String, String>{
                              'value1':
                                  '${_checks.where((DownloadCheck c) => c.state == FileState.missing).length}',
                              'value2':
                                  '${_checks.where((DownloadCheck c) => c.state == FileState.outdated).length}'
                            }),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        key: const ValueKey<String>('downloads-mass'),
                        onPressed: _openMassDownload,
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: Text(tr(
                            'screen.downloads.downloads.screen.mass_download')),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('downloads-storage'),
                        onPressed: _openStorage,
                        icon: const Icon(Icons.folder_open),
                        label: Text(tr(
                            'screen.downloads.downloads.screen.storage_manager')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _checkFiles,
                        icon: const Icon(Icons.fact_check_outlined),
                        label: Text(tr(
                            'screen.downloads.downloads.screen.check_files')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _sendToEreader,
                        icon: const Icon(Icons.devices_other),
                        label: Text(tr('screen.bulk.bulk.bar.send_to_reader')),
                      ),
                    ],
                  ),
                  if (_message != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(_message!, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              _card(
                theme,
                tr('screen.downloads.downloads.screen.what_changed_in_your_stories'),
                <Widget>[
                  Text(
                    tr('screen.downloads.downloads.screen.when_new_copy_of_story_you'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  if (_notices.isEmpty)
                    Text(tr('screen.downloads.downloads.screen.nothing_yet'),
                        style: theme.textTheme.bodyMedium)
                  else
                    for (final Notice notice in _notices.take(12))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(
                          notice.kind == NoticeKind.chapterRemoved
                              ? Icons.link_off
                              : Icons.edit_note,
                        ),
                        title: Text(notice.title),
                        subtitle: Text(
                          tr(
                              'screen.export.import.screen.value1_value2',
                              <String, String>{
                                'value1': notice.detail ?? '',
                                'value2': notice.createdAt == null
                                    ? ''
                                    : tr(
                                        'screen.export.import.screen.value1',
                                        <String, String>{
                                            'value1': DateFormat.yMMMd()
                                                .format(notice.createdAt!)
                                          })
                              }),
                        ),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _queueCard(ThemeData theme) {
    final DownloadJob? job = _job;
    final DownloadProgress? progress =
        AppScope.of(context).downloadQueue.progress;
    if (job == null) {
      return _card(
        theme,
        tr('screen.downloads.downloads.screen.download_queue'),
        <Widget>[
          Text(
            tr('screen.downloads.downloads.screen.no_downloads_yet_use_mass_download'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      );
    }
    final bool running = progress?.isRunning ?? false;
    final bool paused =
        job.state == DownloadJobState.paused || (progress?.isPaused ?? false);
    final bool canCarryOn = job.id != null &&
        !running &&
        (paused ||
            job.state == DownloadJobState.cancelled ||
            job.state == DownloadJobState.queued ||
            job.failed > 0);
    return _card(
      theme,
      tr('screen.downloads.downloads.screen.download_queue'),
      <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                job.kind.label,
                style: theme.textTheme.titleSmall,
              ),
            ),
            StatusChip(
                label: job.state.label, color: theme.colorScheme.primary),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: job.fraction),
        const SizedBox(height: 6),
        Text(
          tr(
              'screen.downloads.downloads.screen.value1_saved_value2_already_up_to',
              <String, String>{
                'value1': '${job.done}',
                'value2': '${job.skipped}',
                'value3': '${job.failed}',
                'value4': '${job.total}'
              }),
          style: theme.textTheme.bodySmall,
        ),
        if (progress != null && progress.message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(progress.message, style: theme.textTheme.bodySmall),
          ),
        if (job.error != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(job.error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (running && !paused)
              OutlinedButton.icon(
                onPressed: () => AppScope.of(context).downloadQueue.pause(),
                icon: const Icon(Icons.pause),
                label: Text(tr('screen.reading.reading.plan.screen.pause')),
              ),
            if (running && paused)
              FilledButton.icon(
                onPressed: () => AppScope.of(context).downloadQueue.resume(),
                icon: const Icon(Icons.play_arrow),
                label: Text(tr('screen.downloads.downloads.screen.resume')),
              ),
            if (running)
              OutlinedButton.icon(
                onPressed: () => AppScope.of(context).downloadQueue.cancel(),
                icon: const Icon(Icons.stop),
                label: Text(tr('common.cancel')),
              ),
            if (canCarryOn && !running)
              FilledButton.icon(
                key: const ValueKey<String>('downloads-resume-job'),
                onPressed: () async {
                  _startQueueRefresh();
                  await AppScope.of(context).downloadQueue.start(job.id!);
                  if (mounted) {
                    await _load();
                  }
                },
                icon: const Icon(Icons.play_arrow),
                label: Text(job.state == DownloadJobState.cancelled
                    ? tr(
                        'screen.downloads.downloads.screen.carry_on_where_it_stopped')
                    : job.state == DownloadJobState.paused
                        ? tr('screen.downloads.downloads.screen.resume')
                        : tr(
                            'screen.downloads.downloads.screen.start_the_queue')),
              ),
            if (job.id != null && job.failed > 0)
              OutlinedButton.icon(
                key: const ValueKey<String>('downloads-retry-failed'),
                onPressed: () async {
                  _startQueueRefresh();
                  await AppScope.of(context).downloadQueue.retryFailed(job.id!);
                  if (mounted) {
                    await _load();
                  }
                },
                icon: const Icon(Icons.refresh),
                label: Text(tr(
                    'screen.downloads.downloads.screen.retry_failed_value1',
                    <String, String>{'value1': '${job.failed}'})),
              ),
          ],
        ),
        if (_failures.isNotEmpty) ...<Widget>[
          const Divider(height: 22),
          Text(tr('screen.downloads.downloads.screen.could_not_be_saved'),
              style: theme.textTheme.titleSmall),
          for (final DownloadJobItem item in _failures.take(25))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.error_outline),
              title: Text(tr(
                  'screen.downloads.downloads.screen.fic_value1_value2',
                  <String, String>{
                    'value1': '${item.workId}',
                    'value2': item.format.label
                  })),
              subtitle: Text(item.error ??
                  tr('screen.downloads.downloads.screen.unknown_problem')),
            ),
        ],
        Text(
          tr('screen.downloads.downloads.screen.the_queue_keeps_its_place_if'),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _card(ThemeData theme, String title, List<Widget> children) {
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

/// The file types AO3 offers, in the order the app shows them.
const List<DownloadFormat> kDownloadFormats = <DownloadFormat>[
  DownloadFormat.epub,
  DownloadFormat.pdf,
  DownloadFormat.mobi,
  DownloadFormat.azw3,
  DownloadFormat.html,
];

class _EreaderChoice {
  const _EreaderChoice({
    required this.work,
    required this.workId,
    required this.target,
    required this.folder,
  });

  final Work work;
  final int workId;
  final EreaderTarget target;
  final String folder;
}

/// Picks a story, a device and a folder for "Send to e-reader".
class _EreaderDialog extends StatefulWidget {
  const _EreaderDialog();

  @override
  State<_EreaderDialog> createState() => _EreaderDialogState();
}

class _EreaderDialogState extends State<_EreaderDialog> {
  final TextEditingController _search = TextEditingController();
  List<Work> _works = const <Work>[];
  Work? _chosen;
  EreaderTarget _target = kEreaderTargets.first;
  String? _folder;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) {
      _find();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    final AppScope scope = AppScope.of(context);
    final List<DownloadCheck> checks = await scope.downloads.checkFiles();
    final List<Work> works = <Work>[];
    final Set<int> seen = <int>{};
    for (final DownloadCheck check in checks) {
      if (!check.record.isCurrent || seen.contains(check.record.workId)) {
        continue;
      }
      final Work? work = await scope.workDao.findById(check.record.workId);
      if (work != null) {
        works.add(work);
        seen.add(work.id!);
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _works = works;
      _loading = false;
    });
  }

  Future<void> _chooseFolder() async {
    final String? chosen = await pickWritableFolder(
      context,
      title: tr('screen.bulk.bulk.bar.which_folder_belongs_to_your_reader'),
      refusal: tr('screen.bulk.bulk.bar.fic_tracker_cannot_write_in_that'),
    );
    if (chosen != null && mounted) {
      setState(() => _folder = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String needle = _search.text.trim().toLowerCase();
    final List<Work> shown = needle.isEmpty
        ? _works
        : _works
            .where((Work work) => work.title.toLowerCase().contains(needle))
            .toList();
    return AlertDialog(
      title: Text(tr('screen.bulk.bulk.bar.send_to_reader')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final EreaderTarget target in kEreaderTargets)
                  ChoiceChip(
                    label: Text(target.name),
                    selected: _target.name == target.name,
                    onSelected: (bool _) => setState(() => _target = target),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _target.advice,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                labelText:
                    tr('screen.downloads.downloads.screen.find_saved_story'),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (shown.isEmpty)
              Text(tr(
                  'screen.downloads.downloads.screen.no_saved_files_yet_download_story'))
            else
              SizedBox(
                height: 160,
                child: ListView(
                  children: <Widget>[
                    for (final Work work in shown.take(50))
                      RadioListTile<int>(
                        dense: true,
                        value: work.id!,
                        // ignore: deprecated_member_use
                        groupValue: _chosen?.id,
                        // ignore: deprecated_member_use
                        onChanged: (int? value) =>
                            setState(() => _chosen = work),
                        title: Text(work.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _folder == null
                        ? tr(
                            'screen.downloads.downloads.screen.no_folder_chosen')
                        : _folder!,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: _chooseFolder,
                  child: Text(tr('settings.backups.folder')),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: _chosen == null || _folder == null
              ? null
              : () => Navigator.of(context).pop(_EreaderChoice(
                    work: _chosen!,
                    workId: _chosen!.id!,
                    target: _target,
                    folder: _folder!,
                  )),
          child: Text(tr('screen.downloads.downloads.screen.copy_the_file')),
        ),
      ],
    );
  }
}
