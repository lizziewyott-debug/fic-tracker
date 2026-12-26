/// Renames one bookmark tag everywhere, or merges several tags into one.
///
/// The screen always shows how many fics change and every affected fic before
/// any button is pressed. Nothing goes to AO3 until "Save to AO3" is pressed
/// and the preview is confirmed. "Apply in the app only" changes this device
/// only and offers Undo.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/models/work.dart';
import '../../core/tags/tag_batch_service.dart';
import '../../core/tags/tag_workshop.dart';
import 'tag_batch_panel.dart';

class TagRenameScreen extends StatefulWidget {
  const TagRenameScreen({
    super.key,
    this.initialFrom = '',
    this.initialSources = const <String>[],
    this.initialTarget = '',
    this.heading,
    this.minGap = kTagBatchMinGap,
    this.wait,
  });

  /// A tag picked for the rename, when the screen opens from a shortcut.
  final String initialFrom;

  /// When not empty, these tags are merged into the target instead of a rename.
  final List<String> initialSources;

  final String initialTarget;
  final String? heading;
  final Duration minGap;
  final TagBatchWait? wait;

  @override
  State<TagRenameScreen> createState() => _TagRenameScreenState();
}

class _TagRenameScreenState extends State<TagRenameScreen> {
  final TextEditingController _target = TextEditingController();
  List<Work> _works = const <Work>[];
  List<String> _tags = const <String>[];
  String? _from;
  bool _loading = true;
  String? _problem;

  bool get _mergeMode => widget.initialSources.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _target.text = widget.initialTarget;
    _target.addListener(_onTargetChanged);
    if (!_mergeMode && widget.initialFrom.trim().isNotEmpty) {
      _from = cleanTagName(widget.initialFrom);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _target.removeListener(_onTargetChanged);
    _target.dispose();
    super.dispose();
  }

  void _onTargetChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    try {
      final AppScope scope = AppScope.of(context);
      final List<Work> works = await scope.workDao.all();
      final List<TagUsage> usage = collectTagUsage(works);
      final List<String> tags = <String>[
        for (final TagUsage item in usage)
          if (item.count > 0) item.name,
      ]..sort(
          (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
      if (!mounted) {
        return;
      }
      setState(() {
        _works = works;
        _tags = tags;
        if (!_mergeMode) {
          final String? current = _from;
          if (current == null ||
              !tags.any((String tag) =>
                  tagWorkshopKey(tag) == tagWorkshopKey(current))) {
            _from = tags.isEmpty ? null : tags.first;
          }
        }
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

  Set<String> get _sources => _mergeMode
      ? widget.initialSources.toSet()
      : <String>{if (_from != null) _from!};

  String get _cleanTarget => cleanTagName(_target.text);

  List<TagChangeRow> get _rows =>
      buildTagReplacePlan(_works, _sources, _cleanTarget);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<TagChangeRow> rows = _rows;
    final String target = _cleanTarget;
    final Set<String> sources = _sources;
    final bool sameSingle = sources.length == 1 &&
        target.isNotEmpty &&
        cleanTagName(sources.first) == target;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.heading ?? tr('tag.rename.title')),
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
                      tr('tag.rename.intro'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_mergeMode)
                      Text(
                        tr('tag.merge.sources', <String, String>{
                          'value1': widget.initialSources.join(', '),
                        }),
                        key: const ValueKey<String>('tag-merge-sources'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else if (_tags.isEmpty)
                      Text(
                        tr('tag.rename.no_tags'),
                        key: const ValueKey<String>('tag-rename-no-tags'),
                        style: theme.textTheme.bodyMedium,
                      )
                    else
                      DropdownButtonFormField<String>(
                        key: const ValueKey<String>('tag-rename-from'),
                        initialValue: _tags.any((String tag) =>
                                _from != null &&
                                tagWorkshopKey(tag) == tagWorkshopKey(_from!))
                            ? _tags.firstWhere((String tag) =>
                                tagWorkshopKey(tag) == tagWorkshopKey(_from!))
                            : null,
                        decoration: InputDecoration(
                          labelText: tr('tag.rename.from_label'),
                          border: const OutlineInputBorder(),
                        ),
                        items: <DropdownMenuItem<String>>[
                          for (final String tag in _tags)
                            DropdownMenuItem<String>(
                              value: tag,
                              child: Text(tag),
                            ),
                        ],
                        onChanged: (String? value) =>
                            setState(() => _from = value),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey<String>('tag-rename-to'),
                      controller: _target,
                      decoration: InputDecoration(
                        labelText: tr('tag.rename.to_label'),
                        hintText: tr('tag.rename.to_hint'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (sources.isNotEmpty && target.isNotEmpty)
                      Text(
                        tr('tag.rename.count',
                            <String, String>{'value1': '${rows.length}'}),
                        key: const ValueKey<String>('tag-rename-count'),
                        style: theme.textTheme.titleMedium,
                      ),
                    if (sources.isNotEmpty && target.isNotEmpty)
                      const SizedBox(height: 4),
                    if (sameSingle)
                      Text(
                        tr('tag.rename.same'),
                        key: const ValueKey<String>('tag-rename-same'),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      )
                    else if (sources.isNotEmpty &&
                        target.isNotEmpty &&
                        rows.isEmpty)
                      Text(
                        tr('tag.rename.none'),
                        key: const ValueKey<String>('tag-rename-none'),
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    if (rows.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      TagChangePreviewList(
                        rows: rows,
                        keyPrefix: 'tag-rename-row',
                      ),
                    ],
                    const SizedBox(height: 16),
                    TagBatchPanel(
                      key: const ValueKey<String>('tag-rename-panel'),
                      rows: rows,
                      actionDescription: _mergeMode
                          ? tr('tag.merge.action', <String, String>{
                              'value1': widget.initialSources.join(', '),
                              'value2': target,
                            })
                          : tr('tag.rename.action', <String, String>{
                              'value1': sources.join(', '),
                              'value2': target,
                            }),
                      onChanged: _load,
                      minGap: widget.minGap,
                      wait: widget.wait,
                      keyPrefix: 'tag-rename',
                    ),
                  ],
                ),
    );
  }
}
