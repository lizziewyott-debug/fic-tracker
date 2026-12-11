/// Hiding works: blocked authors and tags, spoiler control, and showing hidden
/// works again. Hiding never deletes anything.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/org/org_store.dart';
import '../../theme/palettes.dart';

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
    final bool showBlocked = await store.showBlocked();
    final bool spoilers = await store.spoilersOn();
    if (!mounted) {
      return;
    }
    setState(() {
      _authors = authors;
      _tags = tags;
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
      appBar: AppBar(title: const Text('Hiding and spoilers')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          const Text(
            'A blocked author or tag keeps a work out of the library list. It '
            'does not delete the work, and nothing changes on AO3.',
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey<String>('safety-show-blocked'),
            contentPadding: EdgeInsets.zero,
            value: _showBlocked,
            title: const Text('Show the works I hid'),
            subtitle:
                const Text('They come back in the list until you hide them '
                    'again. The names stay on this page.'),
            onChanged: (bool value) async {
              await _store!.setShowBlocked(value);
              await _load();
            },
          ),
          SwitchListTile(
            key: const ValueKey<String>('safety-spoilers'),
            contentPadding: EdgeInsets.zero,
            value: _spoilers,
            title: const Text('Spoiler control'),
            subtitle: const Text('Hide the tags and the summary of works you '
                'have not started. You can show them on the work page.'),
            onChanged: (bool value) async {
              await _store!.setSpoilers(value);
              await _load();
            },
          ),
          const Divider(height: 32),
          Text('Blocked authors',
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('block-author-field'),
                  controller: _author,
                  decoration: const InputDecoration(
                      labelText: 'Author name, as on AO3'),
                  onSubmitted: (String _) => _add('author'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey<String>('block-author-add'),
                onPressed: () => _add('author'),
                child: const Text('Block'),
              ),
            ],
          ),
          for (final String name in _authors)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(name),
              trailing: TextButton(
                onPressed: () => _remove('author', name),
                child: const Text('Unblock'),
              ),
            ),
          if (_authors.isEmpty)
            Text('No authors blocked.',
                style: TextStyle(color: palette.mutedText)),
          const Divider(height: 32),
          Text('Blocked tags',
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('block-tag-field'),
                  controller: _tag,
                  decoration:
                      const InputDecoration(labelText: 'A tag, as on AO3'),
                  onSubmitted: (String _) => _add('tag'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                key: const ValueKey<String>('block-tag-add'),
                onPressed: () => _add('tag'),
                child: const Text('Block'),
              ),
            ],
          ),
          for (final String name in _tags)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(name),
              trailing: TextButton(
                onPressed: () => _remove('tag', name),
                child: const Text('Unblock'),
              ),
            ),
          if (_tags.isEmpty)
            Text('No tags blocked.',
                style: TextStyle(color: palette.mutedText)),
        ],
      ),
    );
  }
}
