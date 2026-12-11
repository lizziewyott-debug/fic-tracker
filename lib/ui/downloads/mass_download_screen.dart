/// Choosing what to save, in bulk: which works, which file types, where.
///
/// The screen shows how many files it will ask AO3 for and how long that takes,
/// before anything starts. AO3 allows one request at a time, at least 5 seconds
/// apart, so the estimate is honest rather than hopeful.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/downloads/download_models.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import 'downloads_screen.dart' show kDownloadFormats;
import 'folder_picker.dart';

enum _Scope {
  pick('Pick works myself'),
  all('Every work in my library'),
  withoutFile('Only works with no file yet'),
  updated('Only works with an outdated file');

  const _Scope(this.label);

  final String label;
}

class MassDownloadScreen extends StatefulWidget {
  const MassDownloadScreen({super.key});

  @override
  State<MassDownloadScreen> createState() => _MassDownloadScreenState();
}

class _MassDownloadScreenState extends State<MassDownloadScreen> {
  _Scope _scope = _Scope.withoutFile;
  List<DownloadFormat> _formats = const <DownloadFormat>[DownloadFormat.epub];
  bool _skipCurrent = true;
  String _folder = '';
  List<Work> _works = const <Work>[];
  final Set<int> _selected = <int>{};
  String _pickSearch = '';
  bool _loading = true;
  bool _starting = false;

  /// The works this run will ask AO3 for.
  List<Work> get _chosen => _scope == _Scope.pick
      ? _works
          .where((Work work) => work.id != null && _selected.contains(work.id))
          .toList()
      : _works;

  /// The works shown in the pick list, with the search applied.
  List<Work> get _pickable {
    final String needle = _pickSearch.trim().toLowerCase();
    final List<Work> shown = needle.isEmpty
        ? _works
        : _works
            .where((Work work) => work.title.toLowerCase().contains(needle))
            .toList();
    return shown.take(300).toList();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _works.isEmpty) {
      final DownloadSettings settings = AppScope.of(context).downloads.settings;
      _formats = settings.formats;
      _skipCurrent = settings.skipCurrent;
      _folder = settings.folder;
      _loadWorks();
    }
  }

  /// True when the list of works was cut short, so the screen can say so.
  bool _capped = false;

  Future<void> _loadWorks() async {
    final AppScope scope = AppScope.of(context);
    setState(() => _loading = true);
    List<Work> works;
    try {
      switch (_scope) {
        case _Scope.pick:
        case _Scope.all:
          works = await scope.workDao.list(
            const WorkQuery(limit: 2000, sort: WorkSort.added),
          );
        case _Scope.withoutFile:
          works = await scope.downloads.worksWithoutFiles(limit: 2000);
        case _Scope.updated:
          works = await scope.downloads.worksWithOldFiles(limit: 200);
      }
    } on Object catch (error) {
      // A library that cannot be read must say so, not spin for ever.
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('The list of works could not be read: $error'),
        ),
      );
      return;
    }
    final bool capped = works.length >= 2000;
    works = works
        .where((Work work) =>
            !work.isExternal &&
            (work.ao3Id ?? '').isNotEmpty &&
            !work.isDeletedOnAo3)
        .toList();
    if (!mounted) {
      return;
    }
    setState(() {
      _works = works;
      _capped = capped;
      _selected.removeWhere(
        (int id) => !works.any((Work work) => work.id == id),
      );
      _loading = false;
    });
  }

  Future<void> _chooseFolder() async {
    final String? chosen = await pickWritableFolder(
      context,
      title: 'Where should downloaded files go?',
      refusal:
          'Fic Tracker cannot write in that folder. It will keep using its '
          'own downloads folder.',
    );
    if (chosen != null && mounted) {
      setState(() => _folder = chosen);
    }
  }

  Future<void> _start() async {
    final List<Work> works = _chosen;
    if (works.isEmpty || _formats.isEmpty) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final DownloadSettings next = scope.downloads.settings.copyWith(
      formats: _formats,
      skipCurrent: _skipCurrent,
      folder: _folder,
    );
    setState(() => _starting = true);
    await scope.downloads.saveSettings(next);
    final int jobId = await scope.downloadQueue.createJob(
      works: works,
      formats: _formats,
      kind: DownloadSource.mass,
      folder: _folder.trim().isEmpty ? null : _folder,
    );
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(true);
    unawaited(scope.downloadQueue.start(jobId));
  }

  void _toggleFormat(DownloadFormat format) {
    final List<DownloadFormat> next = List<DownloadFormat>.of(_formats);
    if (next.contains(format)) {
      if (next.length == 1) {
        return;
      }
      next.remove(format);
    } else {
      next.add(format);
    }
    next.sort(
        (DownloadFormat a, DownloadFormat b) => a.index.compareTo(b.index));
    setState(() => _formats = next);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int files = _chosen.length * _formats.length;
    return Scaffold(
      appBar: AppBar(title: const Text('Mass download')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: <Widget>[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Which works', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      for (final _Scope scope in _Scope.values)
                        RadioListTile<_Scope>(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: scope,
                          // ignore: deprecated_member_use
                          groupValue: _scope,
                          // ignore: deprecated_member_use
                          onChanged: (value) {
                            if (value == null) {
                              return;
                            }
                            setState(() => _scope = value);
                            _loadWorks();
                          },
                          title: Text(scope.label),
                        ),
                      if (_capped)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, bottom: 4),
                          child: Text(
                            'This list stops at 2,000 works. Search the library '
                            'for the others.',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      if (_scope == _Scope.pick) ...<Widget>[
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'Find a work',
                            prefixIcon: Icon(Icons.search),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (String value) =>
                              setState(() => _pickSearch = value),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_selected.length} chosen. Tap a work to choose it.',
                          style: theme.textTheme.bodySmall,
                        ),
                        SizedBox(
                          height: 280,
                          child: _pickable.isEmpty
                              ? const Center(child: Text('No work matches.'))
                              : ListView(
                                  children: <Widget>[
                                    for (final Work work in _pickable)
                                      CheckboxListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        value: work.id != null &&
                                            _selected.contains(work.id),
                                        onChanged: (bool? value) {
                                          final int? id = work.id;
                                          if (id == null) {
                                            return;
                                          }
                                          setState(() {
                                            if (value == true) {
                                              _selected.add(id);
                                            } else {
                                              _selected.remove(id);
                                            }
                                          });
                                        },
                                        title: Text(
                                          work.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ],
                      if (_scope == _Scope.all || _scope == _Scope.pick)
                        Text(
                          'At most 2,000 works at a time. External bookmarks and '
                          'works AO3 no longer shows are skipped.',
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Which files', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final DownloadFormat format in kDownloadFormats)
                            FilterChip(
                              label: Text(format.label),
                              selected: _formats.contains(format),
                              onSelected: (bool _) => _toggleFormat(format),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'These choices are remembered next time.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const Divider(height: 24),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                const Text('Folder'),
                                Text(
                                  _folder.trim().isEmpty
                                      ? 'The app\'s own downloads folder'
                                      : _folder,
                                  style: theme.textTheme.bodySmall,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _chooseFolder,
                            child: const Text('Choose'),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                            'Skip files that are already up to date'),
                        value: _skipCurrent,
                        onChanged: (bool value) =>
                            setState(() => _skipCurrent = value),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Before you start',
                          style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      if (_loading)
                        const LinearProgressIndicator()
                      else ...<Widget>[
                        Text(
                          '${_chosen.length} works, $files '
                          '${files == 1 ? 'file' : 'files'} to ask AO3 for.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          estimateDownloadTime(_chosen.length, _formats.length),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        'You can pause, resume or cancel while it runs. Files '
                        'already saved are kept.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(false),
                              child: const Text('Not now'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              key:
                                  const ValueKey<String>('mass-download-start'),
                              onPressed:
                                  _loading || _starting || _chosen.isEmpty
                                      ? null
                                      : _start,
                              icon: const Icon(Icons.download),
                              label: Text(
                                  _starting ? 'Starting...' : 'Start download'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
