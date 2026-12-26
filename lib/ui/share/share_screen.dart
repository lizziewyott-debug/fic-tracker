/// Share a small list of works with a friend, and open a list a friend sends.
///
/// Nothing leaves the device until I tick the fields, save the file and send it
/// myself. A share file holds no password, no session, no database, no backup
/// and no folder path. Opening one never replaces a value I have and never
/// deletes anything.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reviews/work_review.dart';
import '../../core/share/share_file.dart';
import '../../core/share/share_import.dart';
import '../../theme/palettes.dart';
import '../downloads/folder_picker.dart';
import '../../core/i18n/strings.dart';

class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key, this.preselected = const <int>{}});

  /// Works already ticked when the screen opens, from the library selection.
  final Set<int> preselected;

  static Future<void> open(
    BuildContext context, {
    Set<int> preselected = const <int>{},
  }) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => ShareScreen(preselected: preselected),
        ),
      );

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  List<Work> _works = const <Work>[];
  Map<int, WorkReview> _reviews = const <int, WorkReview>{};
  Set<int> _chosen = <int>{};
  // The safe ticks come from the field itself, so there is one default.
  final Set<ShareField> _fields = <ShareField>{
    for (final ShareField field in ShareField.values)
      if (field.onByDefault) field,
  };

  bool _busy = false;
  String? _sentMessage;
  String? _sentPath;

  ShareFile? _incoming;
  String? _incomingName;
  SharePlan? _plan;
  ShareMode _mode = ShareMode.addOnly;
  ShareReport? _report;
  String? _error;

  @override
  void initState() {
    super.initState();
    _chosen = <int>{...widget.preselected};
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final Map<int, WorkReview> reviews =
        await ReviewStore(scope.settingsDao).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _works = works;
      _reviews = reviews;
    });
  }

  List<Work> get _chosenWorks => <Work>[
        for (final Work work in _works)
          if (work.id != null && _chosen.contains(work.id)) work,
      ];

  String _fileName(DateTime now) {
    final String day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return '$kShareFileNamePrefix-$day.json';
  }

  Future<void> _share() async {
    final Set<int> chosen = _chosen;
    if (chosen.isEmpty) {
      return;
    }
    final String? folder = await pickWritableFolder(
      context,
      title: tr('screen.share.share.screen.where_should_the_share_file_go'),
      refusal:
          tr('screen.export.export.screen.that_folder_cannot_be_written_to'),
    );
    if (folder == null || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _sentMessage = null;
      _sentPath = null;
    });
    try {
      final String name = _fileName(DateTime.now());
      final String path = tr(
          'screen.export.export.screen.value1_value2_value3', <String, String>{
        'value1': folder,
        'value2': Platform.pathSeparator,
        'value3': name
      });
      final String text = shareFileJson(
        works: _chosenWorks,
        fields: _fields,
        reviews: _reviews,
        deviceName: tr('screen.share.share.screen.friend'),
      );
      await File(path).writeAsString(text, flush: true);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _sentMessage = tr(
            'screen.share.share.screen.saved_value1_with_value2_fics_send',
            <String, String>{'value1': name, 'value2': '${chosen.length}'});
        _sentPath = path;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.export.export.screen.the_file_could_not_be_written',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  Future<void> _pickIncoming() async {
    setState(() {
      _error = null;
      _report = null;
      _incoming = null;
      _plan = null;
    });
    final AppScope scope = AppScope.of(context);
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: tr('screen.share.share.screen.choose_the_share_file'),
        type: FileType.custom,
        allowedExtensions: <String>['json'],
      );
      final String? path = picked?.path;
      if (picked == null || path == null || !mounted) {
        return;
      }
      setState(() => _busy = true);
      final ShareFile file = decodeShareFile(await File(path).readAsString());
      final List<Work> existing = await scope.workDao.all();
      final ShareImporter importer = ShareImporter(
        dao: scope.workDao,
        reviews: await ReviewStore(scope.settingsDao).all(),
      );
      final SharePlan plan = importer.preview(file, existing, mode: _mode);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _incoming = file;
        _incomingName = path.split(RegExp(r'[/\\]')).last;
        _plan = plan;
      });
    } on ShareFileException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.export.import.screen.the_file_could_not_be_read',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  void _setMode(ShareMode mode) {
    setState(() {
      _mode = mode;
      _plan = _plan?.withMode(mode);
    });
  }

  Future<void> _apply() async {
    final SharePlan? plan = _plan;
    final ShareFile? file = _incoming;
    if (plan == null || file == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.share.share.screen.add_these_fics')),
        content: Text(
          tr(
              'screen.share.share.screen.backup_is_made_first_value1_fics',
              <String, String>{
                'value1': '${plan.addCount}',
                'value2': '${plan.fillCount}'
              }),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.share.share.screen.add_them')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final ShareImporter importer = ShareImporter(
      dao: scope.workDao,
      reviews: await ReviewStore(scope.settingsDao).all(),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await scope.backupService.createBackup(
          note: tr('screen.share.share.screen.before_adding_share_file'));
      final ShareReport report = await importer.apply(
        plan,
        await scope.workDao.all(),
        saveReview: (int id, WorkReview review) =>
            ReviewStore(scope.settingsDao).save(id, review),
      );
      if (!mounted) {
        return;
      }
      scope.libraryRevision.value++;
      setState(() {
        _busy = false;
        _report = report;
        _incoming = null;
        _plan = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.share.share.screen.the_fics_could_not_be_added',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  void _toggleField(ShareField field, bool value) {
    setState(() {
      if (value) {
        _fields.add(field);
      } else {
        _fields.remove(field);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final SharePlan? plan = _plan;
    final ShareFile? incoming = _incoming;

    return Scaffold(
      appBar: AppBar(title: Text(tr('screen.share.share.screen.share_list'))),
      body: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(
                tr('screen.share.share.screen.share_file_is_small_text_file'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: palette.mutedText),
              ),
              const SizedBox(height: 16),
              _card(
                palette,
                title: tr('screen.share.share.screen.send_fics_to_friend'),
                children: <Widget>[
                  Text(_chosen.isEmpty
                      ? tr('screen.share.share.screen.no_fics_chosen_yet')
                      : tr('screen.share.share.screen.value1_fics_chosen',
                          <String, String>{'value1': '${_chosen.length}'})),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const ValueKey<String>('share-choose-works'),
                    onPressed: _busy ? null : _pickWorks,
                    icon: const Icon(Icons.checklist),
                    label: Text(tr('screen.share.share.screen.choose_fics')),
                  ),
                  const SizedBox(height: 12),
                  Text(tr('screen.share.share.screen.what_the_file_holds'),
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    tr('screen.share.share.screen.your_notes_are_not_field_of'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText),
                  ),
                  for (final ShareField field in ShareField.values)
                    CheckboxListTile(
                      key: ValueKey<String>('share-field-${field.name}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _fields.contains(field),
                      title: Text(field.label),
                      onChanged: _busy
                          ? null
                          : (bool? value) =>
                              _toggleField(field, value ?? false),
                    ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const ValueKey<String>('share-save'),
                    onPressed: _busy ||
                            _chosen.isEmpty ||
                            !_fields.contains(ShareField.title)
                        ? null
                        : _share,
                    icon: const Icon(Icons.save_alt),
                    label: Text(
                        tr('screen.share.share.screen.save_the_share_file')),
                  ),
                  if (_sentMessage != null) ...<Widget>[
                    const SizedBox(height: 8),
                    SelectableText(
                      _sentPath == null
                          ? _sentMessage!
                          : '$_sentMessage\n$_sentPath',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              _card(
                palette,
                title: tr('screen.share.share.screen.open_share_file'),
                children: <Widget>[
                  Text(
                    tr('screen.share.share.screen.choose_the_json_file_friend_sent'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('share-open-file'),
                    onPressed: _busy ? null : _pickIncoming,
                    icon: const Icon(Icons.folder_open),
                    label:
                        Text(tr('screen.share.share.screen.choose_share_file')),
                  ),
                  if (_incomingName != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(_incomingName!, style: theme.textTheme.bodySmall),
                  ],
                  if (incoming != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Semantics(
                      label: tr(
                          'screen.share.share.screen.value1_fics_in_the_file_and',
                          <String, String>{
                            'value1': '${incoming.count}',
                            'value2': incoming.fields.isEmpty
                                ? tr(
                                    'screen.share.share.screen.no_fields_named')
                                : incoming.fields
                                    .map((ShareField f) => f.label)
                                    .join(', ')
                          }),
                      child: Text(
                        tr(
                            'screen.share.share.screen.value1_fics_in_the_file_fields',
                            <String, String>{
                              'value1': '${incoming.count}',
                              'value2': incoming.fields.isEmpty
                                  ? tr('screen.share.share.screen.not_named')
                                  : incoming.fields
                                      .map((ShareField f) => f.label)
                                      .join(', ')
                            }),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    if (incoming.skippedBadEntries > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          tr(
                              'screen.share.share.screen.value1_fics_in_this_file_are',
                              <String, String>{
                                'value1': '${incoming.skippedBadEntries}'
                              }),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error),
                        ),
                      ),
                    const SizedBox(height: 8),
                    for (final ShareMode mode in ShareMode.values)
                      RadioListTile<ShareMode>(
                        key: ValueKey<String>('share-mode-${mode.name}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: mode,
                        groupValue: _mode,
                        title: Text(mode.label),
                        onChanged: (ShareMode? value) {
                          if (value != null) {
                            _setMode(value);
                          }
                        },
                      ),
                    if (plan != null)
                      Text(
                        tr(
                            'screen.share.share.screen.value1_new_value2_to_fill_value3',
                            <String, String>{
                              'value1': '${plan.addCount}',
                              'value2': '${plan.fillCount}',
                              'value3': '${plan.skipCount}'
                            }),
                        style: theme.textTheme.titleSmall,
                      ),
                    const SizedBox(height: 4),
                    for (final ShareCandidate candidate
                        in (plan?.candidates ?? const <ShareCandidate>[])
                            .take(50))
                      Semantics(
                        label: tr(
                            'screen.reader.dictionary.sheet.value1_value2',
                            <String, String>{
                              'value1': candidate.entry.label,
                              'value2': _lineFor(candidate)
                            }),
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(_iconFor(candidate.action), size: 20),
                          title: Text(candidate.entry.label),
                          subtitle: Text(_lineFor(candidate)),
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const ValueKey<String>('share-add'),
                      onPressed: _busy ||
                              plan == null ||
                              plan.addCount + plan.fillCount == 0
                          ? null
                          : _apply,
                      icon: const Icon(Icons.library_add_outlined),
                      label: Text(
                          tr('screen.share.share.screen.add_these_fics_27')),
                    ),
                  ],
                ],
              ),
              if (_busy) ...<Widget>[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                    semanticsLabel: tr('screen.export.import.screen.working')),
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: 12),
                Text(_error!,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.error)),
              ],
              if (_report != null) ...<Widget>[
                const SizedBox(height: 12),
                Card(
                  color: palette.surface,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      tr(
                          'screen.share.share.screen.done_value1_value2',
                          <String, String>{
                            'value1': _report!.summary,
                            'value2': _report!.problems.isEmpty
                                ? ''
                                : '\n${_report!.problems.join('\n')}'
                          }),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(ShareAction action) {
    switch (action) {
      case ShareAction.add:
        return Icons.add_circle_outline;
      case ShareAction.fill:
        return Icons.edit_outlined;
      case ShareAction.skip:
        return Icons.check_circle_outline;
    }
  }

  String _lineFor(ShareCandidate candidate) {
    switch (candidate.action) {
      case ShareAction.add:
        return tr('screen.share.share.screen.new_to_your_library');
      case ShareAction.fill:
        final List<String> parts = <String>[
          ...candidate.fills,
          if (candidate.addsReview)
            tr('screen.sync.sync.devices.screen.review'),
        ];
        return parts.isEmpty
            ? tr('screen.share.share.screen.nothing_to_fill')
            : tr('screen.share.share.screen.fills_only_what_is_empty_value1',
                <String, String>{'value1': parts.join(', ')});
      case ShareAction.skip:
        return tr('screen.share.share.screen.you_already_have_this_one');
    }
  }

  Future<void> _pickWorks() async {
    final Set<int>? chosen = await Navigator.of(context).push<Set<int>>(
      MaterialPageRoute<Set<int>>(
        builder: (BuildContext _) =>
            _ChooseWorksScreen(works: _works, chosen: _chosen),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _chosen = chosen);
    }
  }

  Widget _card(
    AppPalette palette, {
    required String title,
    required List<Widget> children,
  }) {
    return Card(
      color: palette.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Tick the works to share. Search keeps a big library quick.
class _ChooseWorksScreen extends StatefulWidget {
  const _ChooseWorksScreen({required this.works, required this.chosen});

  final List<Work> works;
  final Set<int> chosen;

  @override
  State<_ChooseWorksScreen> createState() => _ChooseWorksScreenState();
}

class _ChooseWorksScreenState extends State<_ChooseWorksScreen> {
  late final Set<int> _chosen = <int>{...widget.chosen};
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final String needle = _search.trim().toLowerCase();
    final List<Work> shown = <Work>[
      for (final Work work in widget.works)
        if (needle.isEmpty ||
            work.title.toLowerCase().contains(needle) ||
            work.authorLine.toLowerCase().contains(needle))
          work,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.share.share.screen.value1_chosen',
            <String, String>{'value1': '${_chosen.length}'})),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('share-choose-done'),
            onPressed: () => Navigator.of(context).pop(_chosen),
            child: Text(tr('screen.bulk.bulk.bar.done')),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                labelText: tr('screen.share.share.screen.search_your_library'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (String value) => setState(() => _search = value),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (BuildContext context, int index) {
                final Work work = shown[index];
                final int? id = work.id;
                return CheckboxListTile(
                  key: ValueKey<String>('share-work-${id ?? index}'),
                  value: id != null && _chosen.contains(id),
                  title: Text(work.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(work.authorLine,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: id == null
                      ? null
                      : (bool? value) => setState(() {
                            if (value ?? false) {
                              _chosen.add(id);
                            } else {
                              _chosen.remove(id);
                            }
                          }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
