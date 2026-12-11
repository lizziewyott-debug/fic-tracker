/// Tag rules: how repeated names are counted, and the main pairing.
///
/// The screen shows what the rules do; it does not change any tag on AO3.
/// Merging two character names changes how my library counts them, nothing
/// more, and it can be undone.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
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
  String? _mainPairing;
  bool _loading = true;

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
      final String? main = await store.mainPairingOverride();
      if (!mounted) {
        return;
      }
      setState(() {
        _relationships = relationships;
        _characters = characters;
        _clashes = TagRules.slashAndAmpersandClashes(relationships);
        _merges = merges;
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
                    subtitle: Text('${tag.count} works'),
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
                    subtitle: Text('${tag.count} works'),
                    trailing: IconButton(
                      tooltip: 'Merge this name into another',
                      icon: const Icon(Icons.merge_outlined),
                      onPressed: () => _mergeCharacter(tag),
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
