/// The sync report: what changed on each fic, an import health report, and a
/// history of past syncs.
///
/// Reports are stored in the settings table, so a backup or a sync file keeps
/// them. No report or diagnostic page holds my AO3 user name.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work_query.dart';
import '../../core/sync/sync_report.dart';
import '../home/home_common.dart';

class SyncReportScreen extends StatefulWidget {
  const SyncReportScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (BuildContext _) => const SyncReportScreen(),
    ));
  }

  @override
  State<SyncReportScreen> createState() => _SyncReportScreenState();
}

class _SyncReportScreenState extends State<SyncReportScreen> {
  bool _loaded = false;
  List<SyncReport> _reports = const <SyncReport>[];
  int _selected = 0;
  Set<SyncChangeType> _filter = <SyncChangeType>{};
  String? _savedPath;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<SyncReport> reports =
        await SyncReportStore(scope.settingsDao).load();
    if (!mounted) {
      return;
    }
    setState(() {
      _reports = reports;
      if (_selected >= reports.length) {
        _selected = 0;
      }
    });
  }

  Future<void> _saveDiagnostic() async {
    if (_reports.isEmpty) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final Directory folder = Directory(p.join(scope.rootFolder, 'diagnostics'));
    final String path = await SyncReportStore(scope.settingsDao)
        .saveDiagnosticPage(_reports[_selected], folder: folder);
    if (!mounted) {
      return;
    }
    setState(() => _savedPath = path);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('sync.report.diagnostic_saved', <String, String>{
        'value1': path,
      })),
    ));
  }

  Future<void> _openLibrary(List<SyncFicChange> changes) async {
    final Set<int> ids = <int>{
      for (final SyncFicChange change in changes)
        if (change.workId != null) change.workId!,
    };
    if (ids.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('sync.report.no_fics_to_open')),
        ));
      }
      return;
    }
    await openHomeLibrary(
      context,
      WorkQuery(workIds: ids),
      tr('sync.report.changed_fics'),
    );
  }

  String _kindLabel(SyncReport report) {
    switch (report.kind.name) {
      case 'importAll':
        return tr('sync.report.kind_import_all');
      case 'bookmarksOnly':
        return tr('sync.report.kind_bookmarks_only');
      case 'full':
        return tr('sync.report.kind_full');
      case 'history':
        return tr('sync.report.kind_history');
      case 'authorCheck':
        return tr('sync.report.kind_authors');
      default:
        return tr('sync.report.kind_routine');
    }
  }

  String _typeLabel(SyncChangeType type) {
    switch (type) {
      case SyncChangeType.newFic:
        return tr('sync.report.type_new_fic');
      case SyncChangeType.newChapter:
        return tr('sync.report.type_new_chapter');
      case SyncChangeType.wordCount:
        return tr('sync.report.type_word_count');
      case SyncChangeType.tags:
        return tr('sync.report.type_tags');
      case SyncChangeType.summary:
        return tr('sync.report.type_summary');
      case SyncChangeType.hiddenOrDeleted:
        return tr('sync.report.type_hidden_deleted');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SyncReport? report = _reports.isEmpty ? null : _reports[_selected];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('sync.report.title')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('report-refresh'),
            onPressed: _load,
            tooltip: tr('sync.report.refresh'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: report == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  tr('sync.report.empty'),
                  key: const ValueKey<String>('report-empty'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (_reports.length > 1)
                  DropdownButtonFormField<int>(
                    key: const ValueKey<String>('report-history'),
                    initialValue: _selected,
                    decoration: InputDecoration(
                      labelText: tr('sync.report.history'),
                      border: const OutlineInputBorder(),
                    ),
                    items: <DropdownMenuItem<int>>[
                      for (int i = 0; i < _reports.length; i++)
                        DropdownMenuItem<int>(
                          value: i,
                          child: Text(
                            '${_kindLabel(_reports[i])} · '
                            '${DateFormat.yMMMd().add_Hm().format(_reports[i].startedAt)}',
                          ),
                        ),
                    ],
                    onChanged: (int? value) {
                      if (value != null) {
                        setState(() {
                          _selected = value;
                          _savedPath = null;
                          _filter = <SyncChangeType>{};
                        });
                      }
                    },
                  ),
                if (_reports.length > 1) const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${_kindLabel(report)} · '
                          '${DateFormat.yMMMd().add_Hm().format(report.startedAt)}',
                          key: const ValueKey<String>('report-heading'),
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(tr('sync.report.summary_line', <String, String>{
                          'value1': '${report.pagesRead}',
                          'value2': '${report.worksSeen}',
                          'value3': '${report.worksNew}',
                          'value4': '${report.worksChanged}',
                          'value5': '${report.worksFlagged}',
                        })),
                        if (report.worksSkipped > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child:
                                Text(tr('sync.report.skipped', <String, String>{
                              'value1': '${report.worksSkipped}',
                            })),
                          ),
                        if (report.health.positionText != null &&
                            report.health.positionText!.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              report.health.positionText!,
                              key: const ValueKey<String>('report-position'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(tr('sync.report.changes_title'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilterChip(
                      key: const ValueKey<String>('report-filter-all'),
                      label: Text(tr('sync.report.filter_all')),
                      selected: _filter.isEmpty,
                      onSelected: (_) =>
                          setState(() => _filter = <SyncChangeType>{}),
                    ),
                    for (final SyncChangeType type in SyncChangeType.values)
                      FilterChip(
                        key: ValueKey<String>('report-filter-${type.name}'),
                        label: Text(_typeLabel(type)),
                        selected: _filter.contains(type),
                        onSelected: (bool on) {
                          setState(() {
                            final Set<SyncChangeType> next = <SyncChangeType>{
                              ..._filter
                            };
                            if (on) {
                              next.add(type);
                            } else {
                              next.remove(type);
                            }
                            _filter = next;
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Builder(builder: (BuildContext context) {
                  final List<SyncFicChange> shown = report.changesOf(_filter);
                  if (shown.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        tr('sync.report.no_changes'),
                        key: const ValueKey<String>('report-no-changes'),
                      ),
                    );
                  }
                  return Column(
                    key: const ValueKey<String>('report-changes'),
                    children: <Widget>[
                      for (final SyncFicChange change in shown)
                        Card(
                          child: ListTile(
                            title: Text(change.title),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(<String>[
                                  for (final SyncChangeType t in change.types)
                                    _typeLabel(t),
                                ].join(', ')),
                                for (final String detail in change.details)
                                  Text(detail),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                }),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey<String>('report-open-library'),
                  onPressed: () => _openLibrary(report.changesOf(_filter)),
                  icon: const Icon(Icons.library_books_outlined),
                  label: Text(tr('sync.report.open_library')),
                ),
                const SizedBox(height: 16),
                Text(tr('sync.report.health_title'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Card(
                  key: const ValueKey<String>('report-health'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (!report.health.hasAnything)
                          Text(tr('sync.report.health_none'))
                        else ...<Widget>[
                          Text(tr('sync.report.health_pages', <String, String>{
                            'value1': '${report.health.pages.length}',
                          })),
                          Text(tr('sync.report.health_found', <String, String>{
                            'value1': '${report.health.totalFound}',
                            'value2':
                                '${report.health.ao3Count ?? tr('sync.report.health_not_shown')}',
                          })),
                          Text(tr('sync.report.health_tags', <String, String>{
                            'value1': '${report.health.totalWithTags}',
                          })),
                          Text(tr(
                              'sync.report.health_unreadable', <String, String>{
                            'value1':
                                '${report.health.unreadablePages + report.health.unreadableWorkPages}',
                          })),
                          if (report.health.positionText != null &&
                              report.health.positionText!.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                tr(
                                    'sync.report.health_position',
                                    <String, String>{
                                      'value1': report.health.positionText!,
                                    }),
                                key: const ValueKey<String>(
                                    'report-health-position'),
                              ),
                            ),
                          if (report.health.countMismatch)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                tr(
                                    'sync.report.health_mismatch',
                                    <String, String>{
                                      'value1': '${report.health.totalFound}',
                                      'value2': '${report.health.ao3Count}',
                                    }),
                                key: const ValueKey<String>(
                                    'report-health-mismatch'),
                                style:
                                    TextStyle(color: theme.colorScheme.error),
                              ),
                            ),
                          for (final SyncHealthPage page in report.health.pages)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(tr(
                                  'sync.report.health_page_line',
                                  <String, String>{
                                    'value1': '${page.page}',
                                    'value2': '${page.found}',
                                    'value3': '${page.withTags}',
                                    'value4': page.unreadable
                                        ? tr(
                                            'sync.report.health_unreadable_word')
                                        : '',
                                  })),
                            ),
                          for (final String problem in report.health.problems)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text('• $problem'),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const ValueKey<String>('report-save-diagnostic'),
                  onPressed: _saveDiagnostic,
                  icon: const Icon(Icons.save_alt),
                  label: Text(tr('sync.report.save_diagnostic')),
                ),
                if (_savedPath != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      tr('sync.report.diagnostic_saved', <String, String>{
                        'value1': _savedPath!,
                      }),
                      key: const ValueKey<String>('report-diagnostic-path'),
                    ),
                  ),
              ],
            ),
    );
  }
}
