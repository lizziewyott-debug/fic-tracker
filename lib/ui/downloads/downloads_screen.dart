/// Downloads: my choices, the queue, my files, an e-reader and what changed.
///
/// Everything here is off until I turn it on, and the only thing that removes a
/// file is my own confirmed choice in the storage manager.
library;

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/downloads/download_models.dart';
import '../../core/downloads/download_queue.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_models.dart';
import '../common/status_chip.dart';
import 'mass_download_screen.dart';
import 'storage_screen.dart';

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
        _say('Keep at least one file type.');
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
    try {
      // getDirectoryPath gives a real folder path on Windows and Android.
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle: 'Where should downloaded files go?',
      );
      if (chosen == null || !mounted) {
        return;
      }
      final bool usable =
          await AppScope.of(context).downloads.canWriteIn(chosen);
      if (!mounted) {
        return;
      }
      if (!usable) {
        _say('Fic Tracker cannot write in that folder. It will keep using its '
            'own downloads folder.');
        return;
      }
      await _save(_settings.copyWith(folder: chosen));
      _say('Downloads now go to $chosen');
    } on Object catch (error) {
      _say('The folder could not be chosen: $error');
    }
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
        ? 'All ${checks.length} files are there and up to date.'
        : '$missing missing, $outdated outdated. See the storage manager.');
  }

  Future<void> _queueOfflineNext() async {
    final AppScope scope = AppScope.of(context);
    setState(() => _busy = true);
    final List<Work> works =
        await scope.downloads.nextToBeRead(_settings.offlineQueueCount);
    if (!mounted) {
      return;
    }
    if (works.isEmpty) {
      setState(() => _busy = false);
      _say(
          'Your To Be Read list is empty, so there is nothing to keep offline.');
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
      _say(
          'Download this work first, then copy it to your ${choice.target.name}.');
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
        title: const Text('Downloads and reading'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Choose files for the queue',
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
                'What to save',
                <Widget>[
                  Text(
                    'AO3 offers its own EPUB, PDF, MOBI, AZW3 and HTML files. Fic '
                    'Tracker saves exactly those files and never rebuilds them.',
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
                    'Your choices are remembered for the next download.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Folder'),
                    subtitle: Text(
                      _settings.folder.trim().isEmpty
                          ? 'The app\'s own downloads folder'
                          : _settings.folder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      key: const ValueKey<String>('downloads-choose-folder'),
                      onPressed: _chooseFolder,
                      child: const Text('Choose'),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Skip files that are already up to date'),
                    subtitle: const Text(
                      'A newer copy is saved as a new file. An older copy is '
                      'never overwritten.',
                    ),
                    value: _settings.skipCurrent,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(skipCurrent: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Only download on Wi-Fi'),
                    value: _settings.wifiOnly,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(wifiOnly: value)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _card(
                theme,
                'Automatic downloads',
                <Widget>[
                  Text(
                    'Both are off until you turn them on. Downloads still wait '
                    'for AO3, one request at a time.',
                    style: theme.textTheme.bodySmall,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Save new bookmarks'),
                    subtitle: const Text('After a sync finds a new bookmark.'),
                    value: _settings.autoDownloadNew,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(autoDownloadNew: value)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Save updated works again'),
                    subtitle: const Text(
                      'When a work gains chapters. The older copy stays.',
                    ),
                    value: _settings.autoDownloadUpdated,
                    onChanged: (bool value) =>
                        _save(_settings.copyWith(autoDownloadUpdated: value)),
                  ),
                  const Divider(height: 20),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title:
                        const Text('Keep my next To Be Read stories offline'),
                    subtitle: const Text(
                      'Fills this list when you open the app. Your top priority '
                      'To Be Read works then open without a connection.',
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
                          'How many stories: ${_settings.offlineQueueCount}',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fewer stories',
                        onPressed: _settings.offlineQueueCount <= 1
                            ? null
                            : () => _save(_settings.copyWith(
                                offlineQueueCount:
                                    _settings.offlineQueueCount - 1)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      IconButton(
                        tooltip: 'More stories',
                        onPressed: _settings.offlineQueueCount >= 20
                            ? null
                            : () => _save(_settings.copyWith(
                                offlineQueueCount:
                                    _settings.offlineQueueCount + 1)),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _queueOfflineNext,
                        child: const Text('Fill now'),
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
                'My files',
                <Widget>[
                  Text(
                    '$_fileCount files use ${sizeLabel(_totalBytes)}. '
                    '$_oldCopies are older copies, kept on purpose.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_checks.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Last check: '
                        '${_checks.where((DownloadCheck c) => c.state == FileState.missing).length} missing, '
                        '${_checks.where((DownloadCheck c) => c.state == FileState.outdated).length} outdated.',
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
                        label: const Text('Mass download'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('downloads-storage'),
                        onPressed: _openStorage,
                        icon: const Icon(Icons.folder_open),
                        label: const Text('Storage manager'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _checkFiles,
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Check files'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _sendToEreader,
                        icon: const Icon(Icons.devices_other),
                        label: const Text('Send to e-reader'),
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
                'What changed in your stories',
                <Widget>[
                  Text(
                    'When a new copy of a story you have started has an edited '
                    'or missing chapter, it is listed here.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  if (_notices.isEmpty)
                    Text('Nothing yet.', style: theme.textTheme.bodyMedium)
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
                          '${notice.detail ?? ''}'
                          '${notice.createdAt == null ? '' : ' · ${DateFormat.yMMMd().format(notice.createdAt!)}'}',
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
        'Download queue',
        <Widget>[
          Text(
            'No downloads yet. Use Mass download to choose works.',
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
      'Download queue',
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
          '${job.done} saved · ${job.skipped} already up to date · '
          '${job.failed} failed · ${job.total} in all',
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
                label: const Text('Pause'),
              ),
            if (running && paused)
              FilledButton.icon(
                onPressed: () => AppScope.of(context).downloadQueue.resume(),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Resume'),
              ),
            if (running)
              OutlinedButton.icon(
                onPressed: () => AppScope.of(context).downloadQueue.cancel(),
                icon: const Icon(Icons.stop),
                label: const Text('Cancel'),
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
                    ? 'Carry on where it stopped'
                    : job.state == DownloadJobState.paused
                        ? 'Resume'
                        : 'Start the queue'),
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
                label: Text('Retry failed (${job.failed})'),
              ),
          ],
        ),
        if (_failures.isNotEmpty) ...<Widget>[
          const Divider(height: 22),
          Text('Could not be saved', style: theme.textTheme.titleSmall),
          for (final DownloadJobItem item in _failures.take(25))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.error_outline),
              title: Text('Work ${item.workId} · ${item.format.label}'),
              subtitle: Text(item.error ?? 'Unknown problem'),
            ),
        ],
        Text(
          'The queue keeps its place. If you close Fic Tracker, open it again '
          'and press Resume to carry on.',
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
    try {
      // ignore: deprecated_member_use
      final String? chosen = await FilePicker.getDirectoryPath(
        dialogTitle: 'Which folder belongs to your e-reader?',
      );
      if (chosen == null || !mounted) {
        return;
      }
      final bool usable =
          await AppScope.of(context).downloads.canWriteIn(chosen);
      if (!mounted) {
        return;
      }
      if (!usable) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content:
                Text('Fic Tracker cannot write in that folder. Try another '
                    'folder, such as the e-reader\'s documents folder.'),
          ),
        );
        return;
      }
      setState(() => _folder = chosen);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('The folder could not be chosen: $error')));
      }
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
      title: const Text('Send to e-reader'),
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
              decoration: const InputDecoration(
                labelText: 'Find a saved story',
                isDense: true,
                border: OutlineInputBorder(),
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
              const Text('No saved files yet. Download a story first.')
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
                    _folder == null ? 'No folder chosen' : _folder!,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: _chooseFolder,
                  child: const Text('Choose folder'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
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
          child: const Text('Copy the file'),
        ),
      ],
    );
  }
}
