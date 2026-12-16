/// Hiding works: blocked authors and tags, spoiler control, and showing hidden
/// works again. Hiding never deletes anything.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/org/org_store.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

class SafetyScreen extends StatefulWidget {
  const SafetyScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const SafetyScreen()));

  @override
  State<SafetyScreen> createState() => _SafetyScreenState();
}

class _SafetyScreenState extends State<SafetyScreen> {
  OrgStore? _store;
  List<String> _authors = <String>[];
  List<String> _tags = <String>[];
  List<String> _bookmarkTags = <String>[];
  bool _showBlocked = false;
  bool _spoilers = false;
  final TextEditingController _author = TextEditingController();
  final TextEditingController _tag = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store == null) {
      final AppScope scope = AppScope.of(context);
      _store = OrgStore(scope.database, scope.workDao);
      _load();
    }
  }

  Future<void> _load() async {
    final OrgStore store = _store!;
    final List<String> authors = await store.blocked('author');
    final List<String> tags = await store.blocked('tag');
    final List<String> bookmarkTags = await store.blocked('bookmark_tag');
    final bool showBlocked = await store.showBlocked();
    final bool spoilers = await store.spoilersOn();
    if (!mounted) {
      return;
    }
    setState(() {
      _authors = authors;
      _tags = tags;
      _bookmarkTags = bookmarkTags;
      _showBlocked = showBlocked;
      _spoilers = spoilers;
    });
  }

  Future<void> _add(String kind) async {
    final TextEditingController field = kind == 'author' ? _author : _tag;
    final String name = field.text.trim();
    if (name.isEmpty) {
      return;
    }
    await _store!.block(kind, name);
    field.clear();
    await _load();
  }

  Future<void> _remove(String kind, String name) async {
    await _store!.unblock(kind, name);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.help.safety'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.settings.safety.screen.blocked_author_or_tag_keeps_fic'),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey<String>('safety-show-blocked'),
            contentPadding: EdgeInsets.zero,
            value: _showBlocked,
            title: Text(tr('screen.settings.safety.screen.show_the_fics_hid')),
            subtitle: Text(
                tr('screen.settings.safety.screen.they_come_back_in_the_list')),
            onChanged: (bool value) async {
              await _store!.setShowBlocked(value);
              await _load();
            },
          ),
          SwitchListTile(
            key: const ValueKey<String>('safety-spoilers'),
            contentPadding: EdgeInsets.zero,
            value: _spoilers,
            title: Text(tr('screen.settings.safety.screen.spoiler_control')),
            subtitle: Text(tr(
                'screen.settings.safety.screen.hide_the_tags_and_the_summary')),
            onChanged: (bool value) async {
              await _store!.setSpoilers(value);
              await _load();
            },
          ),
          const Divider(height: 32),
          Text(tr('screen.settings.safety.screen.blocked_authors'),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('block-author-field'),
                  controller: _author,
                  decoration: InputDecoration(
                      labelText: tr(
                          'screen.settings.safety.screen.author_name_as_on_ao3')),
                  onSubmitted: (String _) => _add('author'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey<String>('block-author-add'),
                onPressed: () => _add('author'),
                child: Text(tr('screen.org.organize.screen.block')),
              ),
            ],
          ),
          for (final String name in _authors)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(name),
              trailing: TextButton(
                onPressed: () => _remove('author', name),
                child: Text(tr('screen.settings.safety.screen.unblock')),
              ),
            ),
          if (_authors.isEmpty)
            Text(tr('screen.settings.safety.screen.no_authors_blocked'),
                style: TextStyle(color: palette.mutedText)),
          const Divider(height: 32),
          Text(tr('screen.settings.safety.screen.blocked_tags'),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('block-tag-field'),
                  controller: _tag,
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.settings.safety.screen.tag_as_on_ao3')),
                  onSubmitted: (String _) => _add('tag'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey<String>('block-tag-add'),
                onPressed: () => _add('tag'),
                child: Text(tr('screen.org.organize.screen.block')),
              ),
            ],
          ),
          for (final String name in _tags)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(name),
              trailing: TextButton(
                onPressed: () => _remove('tag', name),
                child: Text(tr('screen.settings.safety.screen.unblock')),
              ),
            ),
          if (_tags.isEmpty)
            Text(tr('screen.settings.safety.screen.no_tags_blocked'),
                style: TextStyle(color: palette.mutedText)),
          const Divider(height: 32),
          Text(tr('screen.settings.safety.screen.blocked_bookmark_tags'),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          for (final String name in _bookmarkTags)
            ListTile(
              key: ValueKey<String>('unblock-bookmark-tag-$name'),
              contentPadding: EdgeInsets.zero,
              title: Text(name),
              trailing: TextButton(
                onPressed: () => _remove('bookmark_tag', name),
                child: Text(tr('screen.settings.safety.screen.unblock')),
              ),
            ),
          if (_bookmarkTags.isEmpty)
            Text(tr('screen.settings.safety.screen.no_bookmark_tags_blocked'),
                style: TextStyle(color: palette.mutedText)),
        ],
      ),
    );
  }
}
