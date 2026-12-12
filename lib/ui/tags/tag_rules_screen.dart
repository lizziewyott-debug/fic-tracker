/// Tag rules: how repeated names are counted, and the main pairing.
///
/// The screen shows what the rules do; it does not change any tag on AO3.
/// Merging two character names changes how my library counts them, nothing
/// more, and it can be undone.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/tags/canonical_tag.dart';
import '../../core/tags/tag_counts.dart';
import '../../core/tags/tag_merge_store.dart';
import '../../core/tags/tag_rules.dart';

class TagRulesScreen extends StatefulWidget {
  const TagRulesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const TagRulesScreen(),
      ),
    );
  }

  @override
  State<TagRulesScreen> createState() => _TagRulesScreenState();
}

class _TagRulesScreenState extends State<TagRulesScreen> {
  List<TagCount> _relationships = <TagCount>[];
  List<TagCount> _characters = <TagCount>[];
  List<PairClash> _clashes = <PairClash>[];
  List<TagMerge> _merges = <TagMerge>[];
  List<TagMerge> _tagGroups = <TagMerge>[];
  String? _mainPairing;
  bool _loading = true;

  /// The name I want to put in a group, and the name that stays.
  final TextEditingController _groupFrom = TextEditingController();
  final TextEditingController _groupTo = TextEditingController();
  String? _groupError;

  /// The group that is being checked on AO3, and the answer for each group.
  String? _checking;
  final Map<String, String> _canonical = <String, String>{};

  @override
  void dispose() {
    _groupFrom.dispose();
    _groupTo.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final TagCounts counts = TagCounts.fromAppDatabase(scope.database);
    final TagMergeStore store = TagMergeStore.fromAppDatabase(scope.database);
    try {
      final List<TagCount> relationships = await counts.relationshipsCombined();
      final List<TagCount> characters = await counts.charactersCombined();
      final List<TagMerge> merges = await store.all();
      final List<TagMerge> tagGroups = await store.tagMerges();
      final String? main = await store.mainPairingOverride();
      if (!mounted) {
        return;
      }
      setState(() {
        _relationships = relationships;
        _characters = characters;
        _clashes = TagRules.slashAndAmpersandClashes(relationships);
        _merges = merges;
        _tagGroups = tagGroups;
        _mainPairing = main;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
      _say('The tag list could not be read. $error');
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickMainPairing() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Main pairing'),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            child: const Text('AO3s first relationship tag'),
          ),
          for (final TagCount tag in _relationships.take(30))
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(tag.name),
              child: Text(tag.name),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await TagMergeStore.fromAppDatabase(scope.database)
        .setMainPairingOverride(picked);
    if (!mounted) {
      return;
    }
    setState(() => _mainPairing = picked.isEmpty ? null : picked);
    messenger.showSnackBar(
      const SnackBar(content: Text('The main pairing is saved.')),
    );
  }

  Future<void> _mergeCharacter(TagCount from) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final TextEditingController controller =
        TextEditingController(text: from.name);
    final String? into = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Merge this name into another'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Every work with "${from.name}" will count under the other '
                'name. AO3 is not changed.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name to keep'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Merge'),
          ),
        ],
      ),
    );
    controller.dispose();
    final String target = (into ?? '').trim();
    if (target.isEmpty || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    try {
      await TagMergeStore.fromAppDatabase(scope.database)
          .mergeCharacters(from.name, target);
      await _load();
      messenger.showSnackBar(
        const SnackBar(content: Text('The two names are counted as one now.')),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('The names could not be merged. $error')),
      );
    }
  }

  /// Puts two tag names in one group. The tags saved on each fic never change.
  Future<void> _addGroup() async {
    final String from = _groupFrom.text.trim();
    final String to = _groupTo.text.trim();
    if (from.isEmpty || to.isEmpty) {
      setState(
          () => _groupError = 'Type both tag names, then press Add group.');
      return;
    }
    final AppScope scope = AppScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      await TagMergeStore.fromAppDatabase(scope.database).mergeTag(from, to);
      _groupFrom.clear();
      _groupTo.clear();
      if (!mounted) {
        return;
      }
      setState(() => _groupError = null);
      await _load();
      messenger.showSnackBar(
        SnackBar(
          content: Text('"$from" now shows as "$to" in lists and counts.'),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _groupError = error.message);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _groupError = 'The group could not be saved. $error');
      }
    }
  }

  /// Takes a tag group away. The tags saved on each fic were never touched.
  Future<void> _undoGroup(TagMerge merge) async {
    final AppScope scope = AppScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await TagMergeStore.fromAppDatabase(scope.database)
        .unmergeTag(merge.fromName);
    if (mounted) {
      setState(() => _canonical.remove(merge.fromKey));
    }
    await _load();
    messenger.showSnackBar(
      const SnackBar(
          content: Text('The group is gone. The tags are as they were.')),
    );
  }

  /// Reads AO3's own main tag for a group, once, when I press the button.
  Future<void> _checkCanonical(TagMerge merge) async {
    final AppScope scope = AppScope.of(context);
    final String name = merge.toName.trim().isEmpty
        ? merge.fromName.trim()
        : merge.toName.trim();
    final String? syncMissing = scope.syncService == null
        ? 'AO3 is not switched on in this build.'
        : null;
    if (syncMissing != null) {
      setState(() => _canonical[merge.fromKey] = syncMissing);
      return;
    }
    setState(() => _checking = merge.fromKey);
    try {
      final CanonicalTag tag = await CanonicalTagStore(
        database: scope.database,
        sync: scope.syncService!,
      ).lookup(name);
      if (!mounted) {
        return;
      }
      setState(() {
        _checking = null;
        _canonical[merge.fromKey] = tag.mainTag == name
            ? 'AO3 uses "${tag.mainTag}" as the main tag.'
            : 'AO3 uses "${tag.mainTag}" as the main tag for "$name".';
      });
    } on Ao3RateLimited {
      _checkFailed(merge.fromKey,
          'AO3 asked the app to wait. Try again in a few minutes.');
    } on Ao3NeedsSignIn {
      _checkFailed(
          merge.fromKey, 'AO3 needs you to sign in again. Open AO3 and sync.');
    } on Ao3NotFound {
      _checkFailed(merge.fromKey, 'AO3 has no page for "$name".');
    } on Ao3NetworkError {
      _checkFailed(merge.fromKey,
          'AO3 could not be reached. Check the connection, then try again.');
    } on Object catch (error) {
      _checkFailed(merge.fromKey, 'The tag page could not be read. $error');
    }
  }

  void _checkFailed(String key, String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _checking = null;
      _canonical[key] = message;
    });
  }

  Future<void> _unmerge(TagMerge merge) async {
    final AppScope scope = AppScope.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await TagMergeStore.fromAppDatabase(scope.database).unmerge(merge.fromName);
    await _load();
    messenger.showSnackBar(
      const SnackBar(content: Text('The names are separate again.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tag rules')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: <Widget>[
                _section('Main pairing'),
                ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: Text(_mainPairing ?? 'AO3s first relationship tag'),
                  subtitle: const Text(
                    'Used when a work is shown in a list or a card.',
                  ),
                  trailing: TextButton(
                    onPressed: _pickMainPairing,
                    child: const Text('Change'),
                  ),
                ),
                _section('Relationship tags'),
                if (_relationships.isEmpty)
                  const ListTile(title: Text('No relationship tags yet.')),
                for (final TagCount tag in _relationships.take(50))
                  ListTile(
                    dense: true,
                    title: Text(tag.name),
                    subtitle: Text('${tag.count} fics'),
                  ),
                _section('"/" and "&"'),
                if (_clashes.isEmpty)
                  const ListTile(
                    title: Text('No pair is written both ways.'),
                    subtitle: Text(
                      'A "/" pairing and a "&" pairing are never merged.',
                    ),
                  ),
                for (final PairClash clash in _clashes)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: Text('${clash.slashName}  ·  ${clash.andName}'),
                    subtitle: const Text(
                      'Two tags, kept apart. Fix the tag on AO3 to join them.',
                    ),
                  ),
                _section('Character names'),
                if (_characters.isEmpty)
                  const ListTile(title: Text('No character tags yet.')),
                for (final TagCount tag in _characters.take(50))
                  ListTile(
                    dense: true,
                    title: Text(tag.name),
                    subtitle: Text('${tag.count} fics'),
                    trailing: IconButton(
                      tooltip: 'Merge this name into another',
                      icon: const Icon(Icons.merge_outlined),
                      onPressed: () => _mergeCharacter(tag),
                    ),
                  ),
                _section('Tag groups'),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text(
                    'Put tags that mean the same thing in one group. Lists, '
                    'filters and counts then use the main name. The tags saved '
                    'on each fic do not change, and Undo puts the view back.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: <Widget>[
                      TextField(
                        key: const ValueKey<String>('tag-group-from'),
                        controller: _groupFrom,
                        decoration: const InputDecoration(
                          labelText: 'Tag to group, for example Pure Fluff',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey<String>('tag-group-to'),
                        controller: _groupTo,
                        decoration: const InputDecoration(
                          labelText: 'Main tag to keep, for example Fluff',
                          isDense: true,
                        ),
                        onSubmitted: (String _) => _addGroup(),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: <Widget>[
                          FilledButton.icon(
                            key: const ValueKey<String>('tag-group-add'),
                            onPressed: _addGroup,
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add group'),
                          ),
                        ],
                      ),
                      if (_groupError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              _groupError!,
                              key: const ValueKey<String>('tag-group-error'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_tagGroups.isEmpty)
                  const ListTile(
                    title: Text('No tag groups yet.'),
                    subtitle: Text(
                      'A group changes how the app shows a tag. Nothing on AO3 '
                      'changes.',
                    ),
                  ),
                for (final TagMerge merge in _tagGroups)
                  ListTile(
                    key: ValueKey<String>('tag-group-${merge.fromKey}'),
                    dense: true,
                    title: Text('${merge.fromName} → ${merge.toName}'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _canonical[merge.fromKey] ??
                              'AO3 main tag: not checked yet.',
                        ),
                        if (_checking == merge.fromKey)
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: LinearProgressIndicator(),
                          ),
                      ],
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: <Widget>[
                        TextButton(
                          key: ValueKey<String>(
                              'tag-group-check-${merge.fromKey}'),
                          onPressed: _checking == null
                              ? () => _checkCanonical(merge)
                              : null,
                          child: const Text('Check AO3 main tag'),
                        ),
                        TextButton(
                          key: ValueKey<String>(
                              'tag-group-undo-${merge.fromKey}'),
                          onPressed: () => _undoGroup(merge),
                          child: const Text('Undo'),
                        ),
                      ],
                    ),
                  ),
                _section('Merged names'),
                if (_merges.isEmpty)
                  const ListTile(title: Text('No merged names.')),
                for (final TagMerge merge in _merges)
                  ListTile(
                    dense: true,
                    title: Text('${merge.fromName} → ${merge.toName}'),
                    trailing: TextButton(
                      onPressed: () => _unmerge(merge),
                      child: const Text('Separate'),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall,
      ),
    );
  }
}
