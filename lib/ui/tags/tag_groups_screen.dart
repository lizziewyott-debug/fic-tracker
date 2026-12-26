/// My own tag groups, such as "Angst" over several tags.
///
/// A group never changes a tag on a fic. It is a name I can use in a filter, a
/// smart shelf, a search or a count. I can rename a group, change its tags,
/// and undo the change or the group itself.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/tag.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';
import '../../core/tags/tag_group_store.dart';
import '../../core/tags/tag_rules.dart';
import '../library/library_screen.dart';
import '../tags/tag_actions.dart' show TagSuggestion, tagSuggestions;
import '../../core/i18n/strings.dart';

class TagGroupsScreen extends StatefulWidget {
  const TagGroupsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const TagGroupsScreen()));

  @override
  State<TagGroupsScreen> createState() => _TagGroupsScreenState();
}

class _TagGroupsScreenState extends State<TagGroupsScreen> {
  List<TagGroup> _groups = const <TagGroup>[];
  List<TagSuggestion> _suggestions = const <TagSuggestion>[];
  List<Work> _works = const <Work>[];
  bool _loading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    try {
      final List<TagGroup> groups =
          await TagGroupStore.fromAppDatabase(scope.database).all();
      final List<TagSuggestion> suggestions =
          await tagSuggestions(scope.database, limit: 400);
      final List<Work> works = await scope.workDao.all();
      if (!mounted) {
        return;
      }
      setState(() {
        _groups = groups;
        _suggestions = suggestions;
        _works = works;
        _loading = false;
        _problem = null;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _problem = tr(
              'screen.tags.tag.groups.screen.your_tag_groups_could_not_be',
              <String, String>{'value1': describeProblem(error).message});
        });
      }
    }
  }

  int _countFor(TagGroup group) {
    return _works
        .where((Work work) =>
            group.tags.any((String tag) => _workHasTag(work, tag)))
        .length;
  }

  static bool _workHasTag(Work work, String tag) {
    final String want = TagRules.comparisonKey(tag);
    for (final Tag t in work.tags) {
      final String name = t.name;
      if (TagRules.comparisonKey(name) == want) {
        return true;
      }
      if (TagRules.hasSlash(tag) || TagRules.hasAmpersand(tag)) {
        if (TagRules.hasSlash(name) || TagRules.hasAmpersand(name)) {
          if (TagRules.pairKey(name) == TagRules.pairKey(tag) &&
              TagRules.hasAmpersand(name) == TagRules.hasAmpersand(tag)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  Future<TagGroup?> _edit({TagGroup? group}) async {
    final TagGroup? result = await showDialog<TagGroup>(
      context: context,
      builder: (BuildContext context) => _GroupEditor(
        group: group,
        suggestions: _suggestions,
      ),
    );
    if (result == null || !mounted) {
      return null;
    }
    final AppScope scope = AppScope.of(context);
    final TagGroupStore store = TagGroupStore.fromAppDatabase(scope.database);
    try {
      if (group == null) {
        final TagGroup made = await store.create(result.name, result.tags);
        if (mounted) {
          _say(tr('screen.tags.tag.groups.screen.group_value1_is_made',
              <String, String>{'value1': made.name}));
        }
      } else {
        await store.update(group.id!, name: result.name, tags: result.tags);
        if (mounted) {
          _say(
              tr('screen.tags.tag.groups.screen.group_value1_is_saved',
                  <String, String>{'value1': result.name}), undo: () async {
            await store.restore(group);
            await _load();
          });
        }
      }
      await _load();
      scope.libraryRevision.value++;
      return result;
    } on FormatException catch (error) {
      if (mounted) {
        _say(error.message);
      }
      return null;
    }
  }

  Future<void> _remove(TagGroup group) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.tags.tag.groups.screen.remove_the_group_value1',
            <String, String>{'value1': group.name})),
        content: Text(
          tr('screen.tags.tag.groups.screen.the_group_goes_away_no_tag'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.reader.quotes.screen.remove')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final TagGroupStore store = TagGroupStore.fromAppDatabase(scope.database);
    await store.remove(group.id!);
    await _load();
    scope.libraryRevision.value++;
    if (mounted) {
      _say(
          tr('screen.tags.tag.groups.screen.group_value1_is_removed',
              <String, String>{'value1': group.name}), undo: () async {
        await store.restore(group);
        await _load();
      });
    }
  }

  void _say(String message, {Future<void> Function()? undo}) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      action: undo == null
          ? null
          : SnackBarAction(
              label: tr('screen.bulk.bulk.bar.undo'),
              onPressed: () => undo(),
            ),
    ));
  }

  Future<void> _openGroup(TagGroup group) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => Scaffold(
        body: SafeArea(
          child: LibraryScreen(
            initialQuery: WorkQueryForGroup.of(group.name),
          ),
        ),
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
        title: Text(tr('screen.stats.fandom.stats.screen.my_tag_groups')),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('tag-group-new'),
            tooltip: tr('screen.tags.tag.groups.screen.make_group'),
            onPressed: _loading ? null : () => _edit(),
            icon: const Icon(Icons.group_add_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: <Widget>[
                Text(
                  tr('screen.tags.tag.groups.screen.group_is_name_over_several_tags'),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                if (_problem != null)
                  Text(_problem!,
                      style: TextStyle(color: theme.colorScheme.error)),
                if (_groups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('screen.tags.tag.groups.screen.no_groups_yet'),
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tr('screen.tags.tag.groups.screen.press_the_button_above_to_make'),
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _edit(),
                          icon: const Icon(Icons.add),
                          label: Text(
                              tr('screen.tags.tag.groups.screen.make_group')),
                        ),
                      ],
                    ),
                  )
                else
                  for (final TagGroup group in _groups)
                    Card(
                      key: ValueKey<String>('tag-group-${group.id}'),
                      margin: const EdgeInsets.only(top: 10),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: InkWell(
                                    onTap: () => _openGroup(group),
                                    child: Text(
                                      group.name,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                                Text(
                                  tr(
                                      'screen.notes.author.notes.screen.value1_fics',
                                      <String, String>{
                                        'value1': '${_countFor(group)}'
                                      }),
                                  style: theme.textTheme.labelSmall,
                                ),
                                PopupMenuButton<String>(
                                  tooltip: tr(
                                      'screen.tags.tag.groups.screen.group_actions'),
                                  onSelected: (String value) async {
                                    if (value == 'edit') {
                                      await _edit(group: group);
                                    } else if (value == 'remove') {
                                      await _remove(group);
                                    } else {
                                      await _openGroup(group);
                                    }
                                  },
                                  itemBuilder: (BuildContext context) =>
                                      <PopupMenuEntry<String>>[
                                    PopupMenuItem<String>(
                                      value: 'open',
                                      child: Text(tr(
                                          'screen.tags.tag.groups.screen.show_these_fics')),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'edit',
                                      child: Text(tr(
                                          'screen.tags.tag.groups.screen.edit_the_group')),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'remove',
                                      child: Text(tr(
                                          'screen.tags.tag.groups.screen.remove_the_group')),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: <Widget>[
                                for (final String tag in group.tags)
                                  Chip(
                                    label: Text(tag),
                                    visualDensity: VisualDensity.compact,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                const SizedBox(height: 18),
                Text(
                  tr('screen.tags.tag.groups.screen.group_only_reads_your_tags_fic'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}

/// The small helper that keeps the group name in a library filter.
class WorkQueryForGroup {
  static WorkQuery of(String name) => WorkQuery(allTags: <String>{name});
}

class _GroupEditor extends StatefulWidget {
  const _GroupEditor({this.group, required this.suggestions});

  final TagGroup? group;
  final List<TagSuggestion> suggestions;

  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  late final TextEditingController _name =
      TextEditingController(text: widget.group?.name ?? '');
  final TextEditingController _find = TextEditingController();
  final TextEditingController _custom = TextEditingController();
  late final List<String> _tags = <String>[...?widget.group?.tags];
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _find.dispose();
    _custom.dispose();
    super.dispose();
  }

  void _add(String tag) {
    final String clean = tag.trim();
    if (clean.isEmpty) {
      return;
    }
    if (_tags.any((String t) =>
        TagRules.comparisonKey(t) == TagRules.comparisonKey(clean))) {
      return;
    }
    setState(() {
      _tags.add(clean);
      _custom.clear();
    });
  }

  void _save() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() =>
          _error = tr('screen.tags.tag.groups.screen.the_group_needs_name'));
      return;
    }
    if (_tags.isEmpty) {
      setState(() =>
          _error = tr('screen.tags.tag.groups.screen.add_at_least_one_tag'));
      return;
    }
    Navigator.of(context).pop(TagGroup(name: name, tags: _tags));
  }

  @override
  Widget build(BuildContext context) {
    final String typed = _find.text.trim().toLowerCase();
    final List<TagSuggestion> matches = widget.suggestions
        .where((TagSuggestion tag) =>
            (typed.isEmpty || tag.name.toLowerCase().contains(typed)) &&
            !_tags.any((String chosen) =>
                TagRules.comparisonKey(chosen) ==
                TagRules.comparisonKey(tag.name)))
        .take(30)
        .toList();
    return AlertDialog(
      title: Text(widget.group == null
          ? tr('screen.tags.tag.groups.screen.make_tag_group')
          : tr('screen.tags.tag.groups.screen.edit_the_group')),
      content: SizedBox(
        width: 460,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('tag-group-name'),
              controller: _name,
              autofocus: widget.group == null,
              decoration: InputDecoration(
                  labelText: tr('screen.tags.tag.groups.screen.group_name')),
            ),
            const SizedBox(height: 10),
            if (_tags.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final String tag in _tags)
                    InputChip(
                      label: Text(tag),
                      onDeleted: () => setState(() => _tags.remove(tag)),
                      deleteButtonTooltipMessage:
                          tr('screen.tags.tag.groups.screen.take_this_tag_out'),
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _custom,
                    decoration: InputDecoration(
                      labelText:
                          tr('screen.tags.tag.groups.screen.type_tag_name'),
                      isDense: true,
                    ),
                    onSubmitted: _add,
                  ),
                ),
                IconButton(
                  tooltip: tr('screen.tags.tag.groups.screen.add_this_tag'),
                  onPressed: () => _add(_custom.text),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _find,
              decoration: InputDecoration(
                labelText:
                    tr('screen.tags.tag.groups.screen.find_tag_from_your_fics'),
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
              ),
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? Center(
                      child: Text(
                        tr('screen.tags.tag.groups.screen.no_other_tag_matches_that_word'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (BuildContext context, int index) {
                        final TagSuggestion tag = matches[index];
                        return ListTile(
                          dense: true,
                          title: Text(tag.name),
                          subtitle: Text(tr(
                              'screen.notes.author.notes.screen.value1_fics',
                              <String, String>{'value1': '${tag.count}'})),
                          trailing: const Icon(Icons.add, size: 18),
                          onTap: () => _add(tag.name),
                        );
                      },
                    ),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          key: const ValueKey<String>('tag-group-save'),
          onPressed: _save,
          child: Text(tr('common.save')),
        ),
      ],
    );
  }
}
