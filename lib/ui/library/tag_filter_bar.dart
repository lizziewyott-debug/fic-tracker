/// The filter bar that shows the tags the list is filtered by.
///
/// It sits above the library list, shows one chip per tag, lets me remove a
/// chip, choose "all of these" or "any of these", exclude a tag, sort, and save
/// the combination as a saved search or a smart shelf.
library;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/models/work_query.dart';
import '../../core/org/org_store.dart';
import '../../core/tags/tag_group_store.dart';
import '../../core/tags/tag_rules.dart';
import '../../theme/palettes.dart';
import '../tags/tag_actions.dart';
import 'library_controller.dart';
import 'saved_search_store.dart';
import '../../core/i18n/strings.dart';

/// The key the chosen sort is kept under.
const String kTagSortKey = 'library.tag_sort';

class TagFilterBar extends StatefulWidget {
  const TagFilterBar({super.key, required this.controller});

  final LibraryController controller;

  @override
  State<TagFilterBar> createState() => _TagFilterBarState();
}

class _TagFilterBarState extends State<TagFilterBar> {
  final FocusNode _addFocus = FocusNode(debugLabel: 'tag-filter-add');
  int _lastTotal = -1;
  bool _hasGroups = false;

  WorkQuery get _query => widget.controller.query;

  /// The tags that must be present: all of them, or any of them.
  Set<String> get _included =>
      _query.tagMatchAll ? _query.allTags : _query.tags;
  Set<String> get _tags => _query.tags;

  Future<void> _setIncluded(Set<String> next) {
    return widget.controller.setQuery(
      _query.tagMatchAll
          ? _query.copyWith(allTags: next)
          : _query.copyWith(tags: next),
    );
  }

  Future<void> _remove(String tag) =>
      _setIncluded(<String>{..._included}..remove(tag));

  Future<void> _exclude(String tag) => widget.controller.setQuery(
        _query.copyWith(
          excludedTags: <String>{..._query.excludedTags, tag},
          allTags: <String>{..._query.allTags}..remove(tag),
          tags: <String>{..._query.tags}..remove(tag),
        ),
      );

  Future<void> _includeAgain(String tag) => widget.controller.setQuery(
        _query.copyWith(
          excludedTags: <String>{..._query.excludedTags}..remove(tag),
          allTags: _query.tagMatchAll
              ? <String>{..._query.allTags, tag}
              : _query.allTags,
          tags:
              _query.tagMatchAll ? _query.tags : <String>{..._query.tags, tag},
        ),
      );

  Future<void> _removeBookmark(String tag) => widget.controller.setQuery(
        _query.copyWith(
          bookmarkTags: <String>{..._query.bookmarkTags}..remove(tag),
        ),
      );

  Future<void> _excludeBookmark(String tag) => widget.controller.setQuery(
        _query.copyWith(
          excludedBookmarkTags: <String>{..._query.excludedBookmarkTags, tag},
          bookmarkTags: <String>{..._query.bookmarkTags}..remove(tag),
        ),
      );

  Future<void> _includeBookmarkAgain(String tag) => widget.controller.setQuery(
        _query.copyWith(
          excludedBookmarkTags: <String>{..._query.excludedBookmarkTags}
            ..remove(tag),
          bookmarkTags: <String>{..._query.bookmarkTags, tag},
        ),
      );

  Future<void> _clearTags() => widget.controller.setQuery(
        _query.copyWith(
          tags: const <String>{},
          allTags: const <String>{},
          excludedTags: const <String>{},
          bookmarkTags: const <String>{},
          excludedBookmarkTags: const <String>{},
        ),
      );

  Future<void> _setMode(bool all) async {
    if (all == _query.tagMatchAll) {
      return;
    }
    // Moving between the two modes keeps every tag I already chose.
    final Set<String> tags = <String>{..._query.allTags, ..._query.tags};
    await widget.controller.setQuery(
      _query.copyWith(
        tagMatchAll: all,
        allTags: all ? tags : const <String>{},
        tags: all ? const <String>{} : tags,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_announceCount);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadGroups());
  }

  Future<void> _loadGroups() async {
    if (!mounted) {
      return;
    }
    final int count =
        (await TagGroupStore.fromAppDatabase(AppScope.of(context).database)
                .all())
            .length;
    if (mounted) {
      setState(() => _hasGroups = count > 0);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_announceCount);
    _addFocus.dispose();
    super.dispose();
  }

  void _announceCount() {
    final int total = widget.controller.total;
    if (total == _lastTotal || !mounted) {
      return;
    }
    _lastTotal = total;
    // Screen readers hear the new number without moving focus.
    SemanticsService.announce(
      total == 1 ? '1 fic matches' : '$total fics match',
      Directionality.of(context),
    );
  }

  /// Adds one of my tag groups to the filter, as one chip.
  Future<void> _openAddGroup() async {
    final AppScope scope = AppScope.of(context);
    final List<TagGroup> groups =
        await TagGroupStore.fromAppDatabase(scope.database).all();
    if (!mounted || groups.isEmpty) {
      return;
    }
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title:
            Text(tr('screen.library.tag.filter.bar.add_one_of_my_tag_groups')),
        children: <Widget>[
          for (final TagGroup group in groups)
            SimpleDialogOption(
              key: ValueKey<String>('filter-group-${group.id}'),
              onPressed: () => Navigator.of(context).pop(group.name),
              child: Text(tr(
                  'screen.library.tag.filter.bar.value1_value2_tags',
                  <String, String>{
                    'value1': group.name,
                    'value2': '${group.tags.length}'
                  })),
            ),
        ],
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    await _setIncluded(<String>{..._included, picked});
  }

  Future<void> _openAddTag() async {
    final AppScope scope = AppScope.of(context);
    final List<TagSuggestion> all = await tagSuggestions(scope.database);
    if (!mounted) {
      return;
    }
    final Set<String>? picked = await showDialog<Set<String>>(
      context: context,
      builder: (BuildContext context) => _AddTagDialog(
        suggestions: all,
        already: <String>{..._included, ..._query.excludedTags},
        alreadyBookmarks: <String>{
          ..._query.bookmarkTags,
          ..._query.excludedBookmarkTags
        },
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    final Set<String> workTags = <String>{};
    final Set<String> bookmarkTags = <String>{};
    for (final String key in picked) {
      if (key.startsWith('b:')) {
        bookmarkTags.add(key.substring(2));
      } else {
        workTags.add(key.substring(2));
      }
    }
    await widget.controller.setQuery(
      _query.copyWith(
        allTags: _query.tagMatchAll
            ? <String>{..._included, ...workTags}
            : _query.allTags,
        tags:
            _query.tagMatchAll ? _query.tags : <String>{..._tags, ...workTags},
        bookmarkTags: <String>{..._query.bookmarkTags, ...bookmarkTags},
      ),
    );
  }

  Future<void> _saveSearch() async {
    final String? name = await askText(
        context, tr('screen.library.tag.filter.bar.name_this_search'), '');
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await SavedSearchStore(scope.database.db).add(name, _query);
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            tr('screen.library.tag.filter.bar.search_value1_saved_open_it_again',
                <String, String>{'value1': name.trim()}),
          ),
        ),
      );
    }
  }

  Future<void> _saveShelf() async {
    final String? name = await askText(
        context, tr('screen.library.tag.filter.bar.name_the_smart_shelf'), '');
    if (name == null || name.trim().isEmpty || !mounted) {
      return;
    }
    if (_included.isEmpty) {
      // A shelf keeps the tags a work must have, so a filter with only
      // excluded tags cannot be a shelf.
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(
            tr('screen.library.tag.filter.bar.add_at_least_one_tag_before')),
      ));
      return;
    }
    final AppScope scope = AppScope.of(context);
    final OrgStore org = OrgStore(scope.database, scope.workDao);
    // A group name in the bar becomes a group rule, so the shelf keeps
    // working when I add a tag to the group later.
    final Map<String, List<String>> groups =
        await TagGroupStore.fromAppDatabase(scope.database).map();
    final List<String> names = _included.toList()..sort();
    final List<String> groupNames = <String>[
      for (final String name in names)
        if (groups.containsKey(TagRules.comparisonKey(name))) name,
    ];
    final List<String> tags = <String>[
      for (final String name in names)
        if (!groups.containsKey(TagRules.comparisonKey(name))) name,
    ];
    await org.createShelf(
      name.trim(),
      rules: ShelfRules(
        tag: tags.length == 1 ? tags.first : null,
        tags: tags,
        group: groupNames.length == 1 ? groupNames.first : null,
        groups: groupNames,
      ),
    );
    scope.libraryRevision.value++;
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content: Text(tr('screen.tags.tag.actions.smart_shelf_value1_saved',
                <String, String>{'value1': name.trim()}))),
      );
    }
  }

  Future<void> _sort(WorkSort sort) async {
    final AppScope scope = AppScope.of(context);
    await scope.settingsDao.write(kTagSortKey, sort.name);
    if (mounted) {
      await widget.controller.setSort(sort);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final Set<String> included = _included;
    final bool any = !_query.tagMatchAll;
    final bool empty = included.isEmpty &&
        _query.excludedTags.isEmpty &&
        _query.bookmarkTags.isEmpty &&
        _query.excludedBookmarkTags.isEmpty;

    return Material(
      color: palette.surfaceAlt,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (!empty)
                  SegmentedButton<bool>(
                    key: const Key('tag-match-mode'),
                    segments: <ButtonSegment<bool>>[
                      ButtonSegment<bool>(
                          value: true,
                          label: Text(tr(
                              'screen.library.tag.filter.bar.all_of_these'))),
                      ButtonSegment<bool>(
                          value: false,
                          label: Text(tr(
                              'screen.library.tag.filter.bar.any_of_these'))),
                    ],
                    selected: <bool>{_query.tagMatchAll},
                    onSelectionChanged: (Set<bool> value) =>
                        _setMode(value.first),
                    showSelectedIcon: false,
                    style:
                        const ButtonStyle(visualDensity: VisualDensity.compact),
                  ),
                for (final String tag in included)
                  _TagChip(
                    key: ValueKey<String>('include-$tag'),
                    label: tag,
                    excluded: false,
                    onRemove: () => _remove(tag),
                    onExclude: () => _exclude(tag),
                  ),
                for (final String tag in _query.excludedTags)
                  _TagChip(
                    key: ValueKey<String>('exclude-$tag'),
                    label: tag,
                    excluded: true,
                    onRemove: () => _includeAgain(tag),
                    onExclude: () => _remove(tag),
                  ),
                for (final String tag in _query.bookmarkTags)
                  _TagChip(
                    key: ValueKey<String>('bookmark-include-$tag'),
                    label: tag,
                    excluded: false,
                    bookmark: true,
                    onRemove: () => _removeBookmark(tag),
                    onExclude: () => _excludeBookmark(tag),
                  ),
                for (final String tag in _query.excludedBookmarkTags)
                  _TagChip(
                    key: ValueKey<String>('bookmark-exclude-$tag'),
                    label: tag,
                    excluded: true,
                    bookmark: true,
                    onRemove: () => _includeBookmarkAgain(tag),
                    onExclude: () => _removeBookmark(tag),
                  ),
                ActionChip(
                  key: const Key('tag-add'),
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(tr('screen.library.tag.filter.bar.add_tag')),
                  onPressed: _openAddTag,
                  visualDensity: VisualDensity.compact,
                ),
                if (_hasGroups)
                  ActionChip(
                    key: const Key('tag-add-group'),
                    avatar: const Icon(Icons.folder_special_outlined, size: 16),
                    label:
                        Text(tr('screen.library.tag.filter.bar.add_my_group')),
                    onPressed: _openAddGroup,
                    visualDensity: VisualDensity.compact,
                  ),
                if (!empty)
                  TextButton.icon(
                    key: const Key('tag-clear-all'),
                    onPressed: _clearTags,
                    icon: const Icon(Icons.filter_alt_off, size: 16),
                    label: Text(tr('screen.library.tag.filter.bar.clear_all')),
                  ),
                PopupMenuButton<String>(
                  key: const Key('tag-save-menu'),
                  tooltip:
                      tr('screen.library.tag.filter.bar.save_this_combination'),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 20),
                  onSelected: (String value) {
                    if (value == 'search') {
                      _saveSearch();
                    } else {
                      _saveShelf();
                    }
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'search',
                      child: Text(
                          tr('screen.library.tag.filter.bar.save_this_search')),
                    ),
                    PopupMenuItem<String>(
                      value: 'shelf',
                      child: Text(
                          tr('screen.tags.tag.actions.save_as_smart_shelf')),
                    ),
                  ],
                ),
                PopupMenuButton<WorkSort>(
                  key: const Key('tag-sort'),
                  tooltip: tr(
                      'screen.library.tag.filter.bar.sort_the_filtered_list'),
                  icon: const Icon(Icons.sort, size: 20),
                  initialValue: _query.sort,
                  onSelected: _sort,
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<WorkSort>>[
                    for (final WorkSort sort in WorkSort.values)
                      PopupMenuItem<WorkSort>(
                        value: sort,
                        child: Text(tr(
                            'screen.library.library.screen.sort_value1',
                            <String, String>{'value1': sort.label})),
                      ),
                  ],
                ),
                Text(
                  any
                      ? tr('screen.library.tag.filter.bar.any_of_these_16')
                      : tr('screen.library.tag.filter.bar.all_of_these_18'),
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: palette.mutedText),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatefulWidget {
  const _TagChip({
    super.key,
    required this.label,
    required this.excluded,
    required this.onRemove,
    required this.onExclude,
    this.bookmark = false,
  });

  final String label;
  final bool excluded;
  final bool bookmark;
  final VoidCallback onRemove;
  final VoidCallback onExclude;

  @override
  State<_TagChip> createState() => _TagChipState();
}

class _TagChipState extends State<_TagChip> {
  final FocusNode _focus = FocusNode(debugLabel: 'tag-chip');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String said = widget.excluded
        ? tr('screen.library.tag.filter.bar.value1_excluded',
            <String, String>{'value1': widget.label})
        : tr('screen.library.tag.filter.bar.value1_included',
            <String, String>{'value1': widget.label});

    return Focus(
      focusNode: _focus,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        final bool delete = event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.delete ||
                event.logicalKey == LogicalKeyboardKey.backspace);
        if (delete) {
          widget.onRemove();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        label: said,
        button: true,
        child: InputChip(
          key: ValueKey<String>('tag-chip-${widget.label}'),
          label: Text(
            widget.label,
            style: widget.excluded
                ? theme.textTheme.labelMedium?.copyWith(
                    decoration: TextDecoration.lineThrough,
                  )
                : theme.textTheme.labelMedium,
          ),
          avatar: widget.excluded
              ? const Icon(Icons.block, size: 16)
              : (widget.bookmark
                  ? const Icon(Icons.bookmark_outline, size: 16)
                  : null),
          onDeleted: widget.onRemove,
          deleteButtonTooltipMessage: widget.excluded
              ? tr('screen.library.tag.filter.bar.include_this_tag_again')
              : tr('screen.library.tag.filter.bar.remove_this_tag'),
          onPressed: widget.onExclude,
          tooltip: widget.excluded
              ? tr('screen.library.tag.filter.bar.left_out_press_to_change')
              : tr('screen.library.tag.filter.bar.included_press_to_exclude'),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}

class _AddTagDialog extends StatefulWidget {
  const _AddTagDialog({
    required this.suggestions,
    required this.already,
    this.alreadyBookmarks = const <String>{},
  });

  final List<TagSuggestion> suggestions;
  final Set<String> already;
  final Set<String> alreadyBookmarks;

  @override
  State<_AddTagDialog> createState() => _AddTagDialogState();
}

class _AddTagDialogState extends State<_AddTagDialog> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode(debugLabel: 'tag-search');
  final Set<String> _picked = <String>{};

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String typed = _text.text.trim().toLowerCase();
    final List<TagSuggestion> matches = widget.suggestions
        .where((TagSuggestion s) =>
            typed.isEmpty || s.name.toLowerCase().contains(typed))
        .take(40)
        .toList();
    return AlertDialog(
      title: Text(tr('screen.library.tag.filter.bar.add_tag_26')),
      content: SizedBox(
        width: 380,
        height: 420,
        child: Column(
          children: <Widget>[
            TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              decoration: InputDecoration(
                labelText: tr('screen.library.tag.filter.bar.find_tag'),
                prefixIcon: const Icon(Icons.search, size: 20),
              ),
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? Center(
                      child: Text(tr(
                          'screen.library.tag.filter.bar.no_tag_matches_that_word')))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (BuildContext context, int index) {
                        final TagSuggestion tag = matches[index];
                        final String key =
                            '${tag.isBookmark ? 'b' : 't'}:${tag.name}';
                        final bool on = _picked.contains(key);
                        final bool used = tag.isBookmark
                            ? widget.alreadyBookmarks.contains(tag.name)
                            : widget.already.contains(tag.name);
                        return CheckboxListTile(
                          value: on,
                          enabled: !used,
                          dense: true,
                          title: Row(
                            children: <Widget>[
                              if (tag.isBookmark) ...<Widget>[
                                const Icon(Icons.bookmark_outline, size: 15),
                                const SizedBox(width: 4),
                              ],
                              Expanded(child: Text(tag.name)),
                            ],
                          ),
                          subtitle: Text(used
                              ? tr(
                                  'screen.library.tag.filter.bar.already_in_this_filter')
                              : tr(
                                  'screen.notes.author.notes.screen.value1_fics',
                                  <String, String>{'value1': '${tag.count}'})),
                          onChanged: (bool? value) {
                            setState(() {
                              if (value ?? false) {
                                _picked.add(key);
                              } else {
                                _picked.remove(key);
                              }
                            });
                          },
                        );
                      },
                    ),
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
          onPressed: () => Navigator.of(context).pop(_picked),
          child: Text(_picked.length == 1
              ? tr('screen.library.tag.filter.bar.add_tag_31')
              : tr('screen.library.tag.filter.bar.add_value1_tags',
                  <String, String>{'value1': '${_picked.length}'})),
        ),
      ],
    );
  }
}
