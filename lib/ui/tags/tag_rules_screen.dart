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
import '../../core/i18n/strings.dart';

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
      _say(tr('screen.tags.tag.rules.screen.the_tag_list_could_not_be',
          <String, String>{'value1': describeProblem(error).message}));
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
        title: Text(tr('screen.tags.tag.rules.screen.main_pairing')),
        children: <Widget>[
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            child: Text(
                tr('screen.tags.tag.rules.screen.ao3s_first_relationship_tag')),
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
      SnackBar(
          content: Text(
              tr('screen.tags.tag.rules.screen.the_main_pairing_is_saved'))),
    );
  }

  Future<void> _mergeCharacter(TagCount from) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final TextEditingController controller =
        TextEditingController(text: from.name);
    final String? into = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(
            tr('screen.tags.tag.rules.screen.merge_this_name_into_another')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(tr(
                'screen.tags.tag.rules.screen.every_fic_with_value1_will_count',
                <String, String>{'value1': from.name})),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                  labelText: tr('screen.tags.tag.rules.screen.name_to_keep')),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(tr('screen.bulk.bulk.bar.merge')),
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
        SnackBar(
            content: Text(tr(
                'screen.tags.tag.rules.screen.the_two_names_are_counted_as'))),
      );
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.tags.tag.rules.screen.the_names_could_not_be_merged',
                <String, String>{'value1': describeProblem(error).message}))),
      );
    }
  }

  /// Puts two tag names in one group. The tags saved on each fic never change.
  Future<void> _addGroup() async {
    final String from = _groupFrom.text.trim();
    final String to = _groupTo.text.trim();
    if (from.isEmpty || to.isEmpty) {
      setState(() => _groupError =
          tr('screen.tags.tag.rules.screen.type_both_tag_names_then_press'));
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
          content: Text(tr(
              'screen.tags.tag.rules.screen.value1_now_shows_as_value2_in',
              <String, String>{'value1': from, 'value2': to})),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _groupError = error.message);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _groupError = tr(
            'screen.tags.tag.rules.screen.the_group_could_not_be_saved',
            <String, String>{'value1': describeProblem(error).message}));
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
      SnackBar(
          content: Text(
              tr('screen.tags.tag.rules.screen.the_group_is_gone_the_tags'))),
    );
  }

  /// Reads AO3's own main tag for a group, once, when I press the button.
  Future<void> _checkCanonical(TagMerge merge) async {
    final AppScope scope = AppScope.of(context);
    final String name = merge.toName.trim().isEmpty
        ? merge.fromName.trim()
        : merge.toName.trim();
    final String? syncMissing = scope.syncService == null
        ? tr('screen.common.quick.add.dialog.ao3_is_not_switched_on_in')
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
            ? tr('screen.tags.tag.rules.screen.ao3_uses_value1_as_the_main',
                <String, String>{'value1': tag.mainTag})
            : tr('screen.tags.tag.rules.screen.ao3_uses_value1_as_the_main_16',
                <String, String>{'value1': tag.mainTag, 'value2': name});
      });
    } on Ao3RateLimited {
      _checkFailed(merge.fromKey,
          tr('screen.common.quick.add.dialog.ao3_asked_the_app_to_wait'));
    } on Ao3NeedsSignIn {
      _checkFailed(merge.fromKey,
          tr('screen.tags.tag.rules.screen.ao3_needs_you_to_sign_in'));
    } on Ao3NotFound {
      _checkFailed(
          merge.fromKey,
          tr('screen.tags.tag.rules.screen.ao3_has_no_page_for_value1',
              <String, String>{'value1': name}));
    } on Ao3NetworkError {
      _checkFailed(merge.fromKey,
          tr('screen.tags.tag.rules.screen.ao3_could_not_be_reached_check'));
    } on Object catch (error) {
      _checkFailed(
          merge.fromKey,
          tr('screen.tags.tag.rules.screen.the_tag_page_could_not_be',
              <String, String>{'value1': describeProblem(error).message}));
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
      SnackBar(
          content: Text(
              tr('screen.tags.tag.rules.screen.the_names_are_separate_again'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.tagRules'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: <Widget>[
                _section(tr('screen.tags.tag.rules.screen.main_pairing')),
                ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: Text(_mainPairing ??
                      tr('screen.tags.tag.rules.screen.ao3s_first_relationship_tag')),
                  subtitle: Text(
                    tr('screen.tags.tag.rules.screen.used_when_fic_is_shown_in'),
                  ),
                  trailing: TextButton(
                    onPressed: _pickMainPairing,
                    child: Text(tr('screen.looking.rec.card.screen.change')),
                  ),
                ),
                _section(tr('screen.tags.tag.rules.screen.relationship_tags')),
                if (_relationships.isEmpty)
                  ListTile(
                      title: Text(tr(
                          'screen.tags.tag.rules.screen.no_relationship_tags_yet'))),
                for (final TagCount tag in _relationships.take(50))
                  ListTile(
                    dense: true,
                    title: Text(tag.name),
                    subtitle: Text(tr(
                        'screen.notes.author.notes.screen.value1_fics',
                        <String, String>{'value1': '${tag.count}'})),
                  ),
                _section(tr('screen.tags.tag.rules.screen.and')),
                if (_clashes.isEmpty)
                  ListTile(
                    title: Text(tr(
                        'screen.tags.tag.rules.screen.no_pair_is_written_both_ways')),
                    subtitle: Text(
                      tr('screen.tags.tag.rules.screen.pairing_and_pairing_are_never_merged'),
                    ),
                  ),
                for (final PairClash clash in _clashes)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: Text(tr(
                        'screen.tags.tag.rules.screen.value1_value2',
                        <String, String>{
                          'value1': clash.slashName,
                          'value2': clash.andName
                        })),
                    subtitle: Text(
                      tr('screen.tags.tag.rules.screen.two_tags_kept_apart_fix_the'),
                    ),
                  ),
                _section(tr('screen.tags.tag.rules.screen.character_names')),
                if (_characters.isEmpty)
                  ListTile(
                      title: Text(tr(
                          'screen.tags.tag.rules.screen.no_character_tags_yet'))),
                for (final TagCount tag in _characters.take(50))
                  ListTile(
                    dense: true,
                    title: Text(tag.name),
                    subtitle: Text(tr(
                        'screen.notes.author.notes.screen.value1_fics',
                        <String, String>{'value1': '${tag.count}'})),
                    trailing: IconButton(
                      tooltip: tr(
                          'screen.tags.tag.rules.screen.merge_this_name_into_another'),
                      icon: const Icon(Icons.merge_outlined),
                      onPressed: () => _mergeCharacter(tag),
                    ),
                  ),
                _section(tr('screen.tags.tag.rules.screen.tag_groups')),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text(
                    tr('screen.tags.tag.rules.screen.put_tags_that_mean_the_same'),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: <Widget>[
                      TextField(
                        key: const ValueKey<String>('tag-group-from'),
                        controller: _groupFrom,
                        decoration: InputDecoration(
                          labelText: tr(
                              'screen.tags.tag.rules.screen.tag_to_group_for_example_pure'),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey<String>('tag-group-to'),
                        controller: _groupTo,
                        decoration: InputDecoration(
                          labelText: tr(
                              'screen.tags.tag.rules.screen.main_tag_to_keep_for_example'),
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
                            label: Text(
                                tr('screen.tags.tag.rules.screen.add_group')),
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
                  ListTile(
                    title: Text(
                        tr('screen.tags.tag.rules.screen.no_tag_groups_yet')),
                    subtitle: Text(
                      tr('screen.tags.tag.rules.screen.group_changes_how_the_app_shows'),
                    ),
                  ),
                for (final TagMerge merge in _tagGroups)
                  ListTile(
                    key: ValueKey<String>('tag-group-${merge.fromKey}'),
                    dense: true,
                    title: Text(tr(
                        'screen.tags.tag.rules.screen.value1_value2_40',
                        <String, String>{
                          'value1': merge.fromName,
                          'value2': merge.toName
                        })),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _canonical[merge.fromKey] ??
                              tr('screen.tags.tag.rules.screen.ao3_main_tag_not_checked_yet'),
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
                          child: Text(tr(
                              'screen.tags.tag.rules.screen.check_ao3_main_tag')),
                        ),
                        TextButton(
                          key: ValueKey<String>(
                              'tag-group-undo-${merge.fromKey}'),
                          onPressed: () => _undoGroup(merge),
                          child: Text(tr('screen.bulk.bulk.bar.undo')),
                        ),
                      ],
                    ),
                  ),
                _section(tr('screen.tags.tag.rules.screen.merged_names')),
                if (_merges.isEmpty)
                  ListTile(
                      title: Text(
                          tr('screen.tags.tag.rules.screen.no_merged_names'))),
                for (final TagMerge merge in _merges)
                  ListTile(
                    dense: true,
                    title: Text(tr(
                        'screen.tags.tag.rules.screen.value1_value2_40',
                        <String, String>{
                          'value1': merge.fromName,
                          'value2': merge.toName
                        })),
                    trailing: TextButton(
                      onPressed: () => _unmerge(merge),
                      child: Text(tr('screen.tags.tag.rules.screen.separate')),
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
