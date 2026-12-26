/// The sheet behind "Manage" in Favorite tags, and the "Why is this listed?"
/// explanation. Everything here changes only this profile's Home choices:
/// no tag on a fic and nothing on AO3 changes.
library;

import 'package:flutter/material.dart';

import '../../core/home/home_layout.dart';
import '../../core/home/tag_curation.dart';
import '../../core/i18n/strings.dart';
import 'home_common.dart';

class FavoriteTagsResult {
  const FavoriteTagsResult({required this.curation, required this.prefs});

  final HomeTagCuration curation;
  final HomePreferences prefs;
}

Future<FavoriteTagsResult?> showFavoriteTagsManageSheet(
  BuildContext context, {
  required HomeTagCuration curation,
  required List<CuratedTag> tags,
  required HomePreferences prefs,
}) {
  return showModalBottomSheet<FavoriteTagsResult>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => _FavoriteTagsManageSheet(
      initialCuration: curation,
      tags: tags,
      initialPrefs: prefs,
    ),
  );
}

class _FavoriteTagsManageSheet extends StatefulWidget {
  const _FavoriteTagsManageSheet({
    required this.initialCuration,
    required this.tags,
    required this.initialPrefs,
  });

  final HomeTagCuration initialCuration;
  final List<CuratedTag> tags;
  final HomePreferences initialPrefs;

  @override
  State<_FavoriteTagsManageSheet> createState() =>
      _FavoriteTagsManageSheetState();
}

class _FavoriteTagsManageSheetState extends State<_FavoriteTagsManageSheet> {
  late HomeTagCuration _curation = widget.initialCuration;
  late HomePreferences _prefs = widget.initialPrefs;
  final TextEditingController _add = TextEditingController();
  final TextEditingController _ignore = TextEditingController();

  @override
  void dispose() {
    _add.dispose();
    _ignore.dispose();
    super.dispose();
  }

  Future<void> _rename(CuratedTag tag) async {
    final TextEditingController name =
        TextEditingController(text: _curation.renamed[tag.key] ?? '');
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('home.tags.rename_title')),
        content: TextField(
          key: const ValueKey<String>('tag-rename-field'),
          controller: name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('home.tags.rename_label'),
            helperText: tr('home.tags.rename_help'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (String value) =>
              Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(''),
            child: Text(tr('home.tags.rename_clear')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('tag-rename-save'),
            onPressed: () => Navigator.of(dialogContext).pop(name.text.trim()),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    name.dispose();
    if (result == null || !mounted) {
      return;
    }
    setState(() {
      _curation = _curation.withRenamed(tag.key, result);
    });
  }

  void _addIgnored() {
    final String text = _ignore.text.trim();
    if (text.isEmpty) {
      return;
    }
    setState(() {
      _curation = _curation.withIgnored(<String>[..._curation.ignored, text]);
      _ignore.clear();
    });
  }

  void _addTag() {
    final String text = _add.text.trim();
    if (text.isEmpty) {
      return;
    }
    setState(() {
      _curation = _curation.withAdded(text);
      _add.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: 0.92,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      tr('home.tags.manage_title'),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey<String>('tag-manage-done'),
                    onPressed: () => Navigator.of(context).pop(
                      FavoriteTagsResult(curation: _curation, prefs: _prefs),
                    ),
                    child: Text(tr('common.done')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: <Widget>[
                  Text(tr('home.tags.manage_note'),
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const ValueKey<String>('tag-manage-drop-view'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('home.tags.show_drop_view')),
                    subtitle: Text(tr('home.tags.show_drop_view_note')),
                    value: _prefs.showDropTags,
                    onChanged: (bool on) => setState(() {
                      _prefs = _prefs.copyWith(showDropTags: on);
                      _curation = _curation.copyWith(showDropTags: on);
                    }),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          tr('home.tags.min_fics'),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      DropdownButton<int>(
                        key: const ValueKey<String>('tag-manage-min-fics'),
                        value: _prefs.tagMinFics.clamp(1, 10),
                        onChanged: (int? value) {
                          if (value == null) {
                            return;
                          }
                          setState(() {
                            _prefs = _prefs.copyWith(tagMinFics: value);
                            _curation = _curation.copyWith(minFics: value);
                          });
                        },
                        items: <DropdownMenuItem<int>>[
                          for (int i = 1; i <= 10; i++)
                            DropdownMenuItem<int>(value: i, child: Text('$i')),
                        ],
                      ),
                    ],
                  ),
                  const Divider(),
                  Text(tr('home.tags.ignore_title'),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(tr('home.tags.ignore_note'),
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final String name in _curation.ignored)
                        InputChip(
                          key: ValueKey<String>('tag-ignore-$name'),
                          label: Text(name),
                          onDeleted: () => setState(() {
                            _curation = _curation.withIgnored(_curation.ignored
                                .where((String n) =>
                                    n.toLowerCase() != name.toLowerCase())
                                .toList(growable: false));
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>('tag-ignore-field'),
                          controller: _ignore,
                          onSubmitted: (_) => _addIgnored(),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: tr('home.tags.ignore_hint'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const ValueKey<String>('tag-ignore-add'),
                        onPressed: _addIgnored,
                        child: Text(tr('home.tags.ignore_add')),
                      ),
                    ],
                  ),
                  if (!_curation.usesDefaultIgnoreList)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const ValueKey<String>('tag-ignore-default'),
                        onPressed: () => setState(() {
                          _curation = _curation.useDefaultIgnored();
                        }),
                        child: Text(tr('home.tags.ignore_use_default')),
                      ),
                    ),
                  const Divider(),
                  Text(tr('home.tags.add_title'),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(tr('home.tags.add_note'),
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>('tag-add-field'),
                          controller: _add,
                          onSubmitted: (_) => _addTag(),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: tr('home.tags.add_hint'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const ValueKey<String>('tag-add-button'),
                        onPressed: _addTag,
                        child: Text(tr('home.tags.add_button')),
                      ),
                    ],
                  ),
                  if (_curation.added.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final String name in _curation.added)
                          InputChip(
                            label: Text(name),
                            onDeleted: () => setState(() {
                              _curation = _curation.withoutAdded(name);
                            }),
                          ),
                      ],
                    ),
                  ],
                  const Divider(),
                  Text(tr('home.tags.all_tags_title'),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(tr('home.tags.all_tags_note'),
                      style: theme.textTheme.bodySmall),
                  if (widget.tags.isEmpty)
                    HomeEmpty(text: tr('home.tags.empty'))
                  else
                    for (final CuratedTag tag in widget.tags)
                      ListTile(
                        key: ValueKey<String>('tag-manage-${tag.key}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          tag.name,
                          style: TextStyle(
                            decoration:
                                tag.hidden ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        subtitle:
                            Text(tr('home.tags.line_rated', <String, String>{
                          'value1': '${tag.ficCount}',
                          'value2': tag.ratedCount == 0
                              ? tr('home.tags.no_rating')
                              : tag.averageRating.toStringAsFixed(1),
                        })),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            IconButton(
                              tooltip: tag.pinned
                                  ? tr('home.tags.unpin')
                                  : tr('home.tags.pin'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() {
                                _curation =
                                    _curation.withPinned(tag.key, !tag.pinned);
                              }),
                              icon: Icon(
                                tag.pinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 19,
                              ),
                            ),
                            IconButton(
                              tooltip: tag.hidden
                                  ? tr('home.tags.unhide')
                                  : tr('home.tags.hide'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() {
                                _curation =
                                    _curation.withHidden(tag.key, !tag.hidden);
                              }),
                              icon: Icon(
                                tag.hidden
                                    ? Icons.visibility
                                    : Icons.visibility_off_outlined,
                                size: 19,
                              ),
                            ),
                            IconButton(
                              key: ValueKey<String>('tag-rename-${tag.key}'),
                              tooltip: tr('home.tags.rename'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _rename(tag),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Explains how one tag earned its place on the list.
Future<void> showWhyTagListed(
  BuildContext context,
  CuratedTag tag,
  bool bookmark,
) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final ThemeData theme = Theme.of(dialogContext);
      final List<Widget> rows = <Widget>[];
      if (bookmark) {
        rows.add(Text(tr('home.tags.why_bookmark',
            <String, String>{'value1': '${tag.ficCount}'})));
      } else {
        rows.add(Text(tr('home.tags.why_intro',
            <String, String>{'value1': '${tag.ficCount}'})));
        rows.add(const SizedBox(height: 8));
        rows.add(Text(tr('home.tags.why_rated', <String, String>{
          'value1': '${tag.ratedCount}',
          'value2': tag.ratedCount == 0
              ? tr('home.tags.no_rating')
              : tag.averageRating.toStringAsFixed(1),
        })));
        rows.add(Text(tr('home.tags.why_favourites',
            <String, String>{'value1': '${tag.favourites}'})));
        rows.add(Text(tr('home.tags.why_finished', <String, String>{
          'value1': '${tag.finished}',
          'value2': '${tag.dropped}',
        })));
        rows.add(Text(tr('home.tags.why_recent',
            <String, String>{'value1': '${tag.recentCount}'})));
        rows.add(Text(tr('home.tags.why_score',
            <String, String>{'value1': '${(tag.score * 100).round()}'})));
        if (tag.pinned) {
          rows.add(const SizedBox(height: 6));
          rows.add(Text(tr('home.tags.why_pinned')));
        }
        if (tag.manual) {
          rows.add(const SizedBox(height: 6));
          rows.add(Text(tr('home.tags.why_manual')));
        }
      }
      if (tag.originalName != tag.name) {
        rows.add(const SizedBox(height: 6));
        rows.add(Text(tr('home.tags.why_renamed', <String, String>{
          'value1': tag.originalName,
        })));
      }
      rows.add(const SizedBox(height: 8));
      rows.add(Text(tr('home.tags.why_unchanged'),
          style: theme.textTheme.bodySmall));
      return AlertDialog(
        title: Text(tr('home.tags.why_title', <String, String>{
          'value1': tag.name,
        })),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows,
          ),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.close')),
          ),
        ],
      );
    },
  );
}
