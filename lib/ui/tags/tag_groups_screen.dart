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
          _problem = 'Your tag groups could not be read: $error';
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
          _say('Group “${made.name}” is made.');
        }
      } else {
        await store.update(group.id!, name: result.name, tags: result.tags);
        if (mounted) {
          _say('Group “${result.name}” is saved.', undo: () async {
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
        title: Text('Remove the group “${group.name}”?'),
        content: const Text(
          'The group goes away. No tag on any fic changes, and no fic is '
          'touched.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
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
      _say('Group “${group.name}” is removed.', undo: () async {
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
              label: 'Undo',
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
        title: const Text('My tag groups'),
        actions: <Widget>[
          IconButton(
            key: const ValueKey<String>('tag-group-new'),
            tooltip: 'Make a group',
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
                  'A group is a name over several tags, such as “Angst”. Use '
                  'it in a filter, a smart shelf, a search or a count. The tags '
                  'on each fic stay exactly as AO3 wrote them.',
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
                          'No groups yet.',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Press the button above to make one. Pick the tags '
                          'from your own library, or type a tag name.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _edit(),
                          icon: const Icon(Icons.add),
                          label: const Text('Make a group'),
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
                                  '${_countFor(group)} fics',
                                  style: theme.textTheme.labelSmall,
                                ),
                                PopupMenuButton<String>(
                                  tooltip: 'Group actions',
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
                                      const <PopupMenuEntry<String>>[
                                    PopupMenuItem<String>(
                                      value: 'open',
                                      child: Text('Show these fics'),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'edit',
                                      child: Text('Edit the group'),
                                    ),
                                    PopupMenuItem<String>(
                                      value: 'remove',
                                      child: Text('Remove the group'),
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
                  'A group only reads your tags. Fic Tracker never changes a '
                  'tag on AO3.',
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
      setState(() => _error = 'The group needs a name.');
      return;
    }
    if (_tags.isEmpty) {
      setState(() => _error = 'Add at least one tag.');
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
      title: Text(widget.group == null ? 'Make a tag group' : 'Edit the group'),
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
              decoration: const InputDecoration(labelText: 'Group name'),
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
                      deleteButtonTooltipMessage: 'Take this tag out',
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _custom,
                    decoration: const InputDecoration(
                      labelText: 'Type a tag name',
                      isDense: true,
                    ),
                    onSubmitted: _add,
                  ),
                ),
                IconButton(
                  tooltip: 'Add this tag',
                  onPressed: () => _add(_custom.text),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _find,
              decoration: const InputDecoration(
                labelText: 'Find a tag from your fics',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
              ),
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? Center(
                      child: Text(
                        'No other tag matches that word.',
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
                          subtitle: Text('${tag.count} fics'),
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('tag-group-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
