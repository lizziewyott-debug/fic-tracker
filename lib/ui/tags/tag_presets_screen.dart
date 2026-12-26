/// Saved tag presets: a named set of tags, such as "Read, Favorite, Reread",
/// that can be applied together to one fic or many.
///
/// Applying a preset uses the same preview, "Save to AO3" and "Apply in the
/// app only" rules as a tag rename. Deleting a preset never deletes fics or
/// bookmarks.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_batch_service.dart';
import '../../core/tags/tag_batch_store.dart';
import '../../core/tags/tag_workshop.dart';
import 'tag_batch_panel.dart';

class TagPresetsScreen extends StatefulWidget {
  const TagPresetsScreen({
    super.key,
    this.minGap = kTagBatchMinGap,
    this.wait,
  });

  final Duration minGap;
  final TagBatchWait? wait;

  @override
  State<TagPresetsScreen> createState() => _TagPresetsScreenState();
}

class _TagPresetsScreenState extends State<TagPresetsScreen> {
  List<TagPreset> _presets = const <TagPreset>[];
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<TagPreset> presets =
          await TagPresetStore.fromAppDatabase(scope.database).list();
      if (!mounted) {
        return;
      }
      setState(() {
        _presets = presets;
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = describeProblem(error).message;
      });
    }
  }

  Future<void> _edit([TagPreset? preset]) async {
    final _PresetDraft? draft = await showDialog<_PresetDraft>(
      context: context,
      builder: (BuildContext context) => _PresetEditDialog(preset: preset),
    );
    if (draft == null || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      await TagPresetStore.fromAppDatabase(scope.database).save(
        id: preset?.id,
        name: draft.name,
        tags: draft.tags,
      );
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr('tag.preset.save_failed',
                <String, String>{'value1': describeProblem(error).message}))),
      );
      return;
    }
    if (mounted) {
      await _load();
    }
  }

  Future<void> _delete(TagPreset preset) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('tag.preset.delete_title')),
        content: Text(tr(
            'tag.preset.delete_body', <String, String>{'value1': preset.name})),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('tag-preset-delete-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('tag-preset-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('tag.preset.delete')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await TagPresetStore.fromAppDatabase(scope.database).delete(preset.id);
    if (mounted) {
      await _load();
    }
  }

  Future<void> _use(TagPreset preset) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (BuildContext _) => TagPresetApplyScreen(
        preset: preset,
        minGap: widget.minGap,
        wait: widget.wait,
      ),
    ));
    if (mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('tag.preset.title')),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              key: const ValueKey<String>('tag-preset-new'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(tr('tag.preset.new')),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                            tr('tag.tools.problem',
                                <String, String>{'value1': _problem!}),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Text(tr('tag.preset.intro'),
                        style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 12),
                    if (_presets.isEmpty)
                      Text(
                        tr('tag.preset.none'),
                        key: const ValueKey<String>('tag-preset-none'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else
                      for (final TagPreset preset in _presets)
                        Card(
                          key: ValueKey<String>('tag-preset-${preset.id}'),
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text(preset.name),
                            subtitle: Text(
                              preset.tags.isEmpty
                                  ? tr('tag.preset.no_tags')
                                  : preset.tags.join(', '),
                            ),
                            trailing: Wrap(
                              spacing: 2,
                              children: <Widget>[
                                TextButton(
                                  key: ValueKey<String>(
                                      'tag-preset-use-${preset.id}'),
                                  onPressed: () => _use(preset),
                                  child: Text(tr('tag.preset.use')),
                                ),
                                IconButton(
                                  key: ValueKey<String>(
                                      'tag-preset-edit-${preset.id}'),
                                  tooltip: tr('tag.preset.edit'),
                                  onPressed: () => _edit(preset),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  key: ValueKey<String>(
                                      'tag-preset-delete-${preset.id}'),
                                  tooltip: tr('tag.preset.delete'),
                                  onPressed: () => _delete(preset),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
    );
  }
}

class _PresetDraft {
  const _PresetDraft(this.name, this.tags);

  final String name;
  final List<String> tags;
}

class _PresetEditDialog extends StatefulWidget {
  const _PresetEditDialog({this.preset});

  final TagPreset? preset;

  @override
  State<_PresetEditDialog> createState() => _PresetEditDialogState();
}

class _PresetEditDialogState extends State<_PresetEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _tags;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.preset?.name ?? '');
    _tags = TextEditingController(text: widget.preset?.tags.join(', ') ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _tags.dispose();
    super.dispose();
  }

  void _save() {
    final String name = cleanTagName(_name.text);
    if (name.isEmpty) {
      setState(() => _error = tr('tag.preset.name_needed'));
      return;
    }
    final List<String> tags = <String>[];
    final Set<String> seen = <String>{};
    for (final String part in _tags.text.split(RegExp(r'[,\n]'))) {
      final String tag = cleanTagName(part);
      if (tag.isNotEmpty && seen.add(tagWorkshopKey(tag))) {
        tags.add(tag);
      }
    }
    Navigator.of(context).pop(_PresetDraft(name, tags));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.preset == null
          ? tr('tag.preset.new_title')
          : tr('tag.preset.edit_title')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('tag-preset-name'),
              controller: _name,
              decoration: InputDecoration(
                labelText: tr('tag.preset.name_label'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('tag-preset-tags'),
              controller: _tags,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr('tag.preset.tags_label'),
                hintText: tr('tag.preset.tags_hint'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              tr('tag.preset.edit_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('tag-preset-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('tag-preset-save'),
          onPressed: _save,
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}

/// Picks one or many fics and applies a preset to them.
class TagPresetApplyScreen extends StatefulWidget {
  const TagPresetApplyScreen({
    super.key,
    required this.preset,
    this.minGap = kTagBatchMinGap,
    this.wait,
  });

  final TagPreset preset;
  final Duration minGap;
  final TagBatchWait? wait;

  @override
  State<TagPresetApplyScreen> createState() => _TagPresetApplyScreenState();
}

class _TagPresetApplyScreenState extends State<TagPresetApplyScreen> {
  List<Work> _works = const <Work>[];
  final Set<int> _selected = <int>{};
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> works = await scope.workDao.all();
      works.sort((Work a, Work b) =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      if (!mounted) {
        return;
      }
      setState(() {
        _works = works;
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _problem = describeProblem(error).message;
      });
    }
  }

  List<Work> get _selectedWorks => <Work>[
        for (final Work work in _works)
          if (work.id != null && _selected.contains(work.id)) work,
      ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Work> selectedWorks = _selectedWorks;
    final List<TagChangeRow> rows =
        buildTagAddPlan(selectedWorks, widget.preset.tags);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('tag.preset.apply_title',
            <String, String>{'value1': widget.preset.name})),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                            tr('tag.tools.problem',
                                <String, String>{'value1': _problem!}),
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: Text(tr('common.tryAgain')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: <Widget>[
                    Text(
                      tr('tag.preset.apply_intro', <String, String>{
                        'value1': widget.preset.tags.isEmpty
                            ? tr('tag.preset.no_tags')
                            : widget.preset.tags.join(', '),
                      }),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        OutlinedButton(
                          key: const ValueKey<String>('tag-preset-select-all'),
                          onPressed: () => setState(() {
                            _selected
                              ..clear()
                              ..addAll(<int>[
                                for (final Work work in _works)
                                  if (work.id != null) work.id!,
                              ]);
                          }),
                          child: Text(tr('tag.preset.select_all')),
                        ),
                        TextButton(
                          key: const ValueKey<String>('tag-preset-clear'),
                          onPressed: () => setState(_selected.clear),
                          child: Text(tr('tag.preset.clear')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('tag.preset.selected_count', <String, String>{
                        'value1': '${selectedWorks.length}',
                        'value2': selectedWorks.length == 1 ? '' : 's',
                      }),
                      key: const ValueKey<String>('tag-preset-selected-count'),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    if (_works.isEmpty)
                      Text(tr('tag.preset.no_fics'),
                          key: const ValueKey<String>('tag-preset-no-fics'))
                    else
                      for (final Work work in _works)
                        CheckboxListTile(
                          key: ValueKey<String>('tag-preset-work-${work.id}'),
                          value: work.id != null && _selected.contains(work.id),
                          onChanged: work.id == null
                              ? null
                              : (bool? on) => setState(() {
                                    if (on == true) {
                                      _selected.add(work.id!);
                                    } else {
                                      _selected.remove(work.id);
                                    }
                                  }),
                          title: Text(work.title,
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            bookmarkTagNames(work).isEmpty
                                ? tr('tag.preset.no_bookmark_tags')
                                : bookmarkTagNames(work).join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          dense: true,
                        ),
                    if (selectedWorks.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      Text(
                        tr('tag.preset.affected_count', <String, String>{
                          'value1': '${rows.length}',
                          'value2': rows.length == 1 ? '' : 's',
                        }),
                        key:
                            const ValueKey<String>('tag-preset-affected-count'),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            tr('tag.preset.already'),
                            key: const ValueKey<String>('tag-preset-already'),
                            style: theme.textTheme.bodyMedium,
                          ),
                        )
                      else ...<Widget>[
                        const SizedBox(height: 6),
                        TagChangePreviewList(
                          rows: rows,
                          keyPrefix: 'tag-preset-row',
                        ),
                      ],
                      const SizedBox(height: 16),
                      TagBatchPanel(
                        key: const ValueKey<String>('tag-preset-panel'),
                        rows: rows,
                        actionDescription:
                            tr('tag.preset.action', <String, String>{
                          'value1': widget.preset.name,
                        }),
                        onChanged: _load,
                        minGap: widget.minGap,
                        wait: widget.wait,
                        keyPrefix: 'tag-preset',
                      ),
                    ],
                  ],
                ),
    );
  }
}
