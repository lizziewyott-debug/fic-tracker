/// Private notes about authors: who they are, what they write, what to expect.
///
/// These notes stay in my library. They are not sent to AO3, and they are not
/// comments. Nothing here changes anything on AO3.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/notes/author_note_store.dart';
import '../../core/i18n/strings.dart';

class AuthorNotesScreen extends StatefulWidget {
  const AuthorNotesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AuthorNotesScreen(),
      ),
    );
  }

  @override
  State<AuthorNotesScreen> createState() => _AuthorNotesScreenState();
}

class _AuthorNotesScreenState extends State<AuthorNotesScreen> {
  List<AuthorNote> _notes = <AuthorNote>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<AuthorNote> notes =
        await AuthorNoteStore.fromAppDatabase(scope.database).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _notes = notes;
      _loading = false;
    });
  }

  Future<void> _addNote() async {
    final AppScope scope = AppScope.of(context);
    final AuthorNoteStore store =
        AuthorNoteStore.fromAppDatabase(scope.database);
    final List<AuthorChoice> authors = await store.authors();
    if (!mounted) {
      return;
    }
    if (authors.isEmpty) {
      _say(tr('screen.notes.author.notes.screen.there_are_no_authors_in_your'));
      return;
    }
    final AuthorChoice? picked = await showDialog<AuthorChoice>(
      context: context,
      builder: (BuildContext context) => _AuthorPicker(authors: authors),
    );
    if (picked == null || !mounted) {
      return;
    }
    await _edit(picked.id, picked.name, await store.read(picked.id) ?? '');
  }

  Future<void> _edit(int authorId, String name, String current) async {
    final TextEditingController controller =
        TextEditingController(text: current);
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(tr('screen.notes.author.notes.screen.note_about_value1',
            <String, String>{'value1': name})),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 6,
          minLines: 3,
          decoration: InputDecoration(
            hintText: tr(
                'screen.notes.author.notes.screen.what_want_to_remember_about_this'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('common.save')),
          ),
        ],
      ),
    );
    final String text = controller.text;
    controller.dispose();
    if (save != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await AuthorNoteStore.fromAppDatabase(scope.database).save(authorId, text);
    await _load();
    if (mounted) {
      _say(text.trim().isEmpty
          ? tr('screen.notes.author.notes.screen.the_note_is_removed')
          : tr('screen.notes.author.notes.screen.the_note_is_saved'));
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.organize.authorNotes'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addNote,
        icon: const Icon(Icons.person_add_alt),
        label: Text(tr('screen.notes.author.notes.screen.add_note')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _notes.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      tr('screen.notes.author.notes.screen.no_author_notes_yet_press_add'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: _notes.length,
                  itemBuilder: (BuildContext context, int index) {
                    final AuthorNote note = _notes[index];
                    return ListTile(
                      leading: const Icon(Icons.sticky_note_2_outlined),
                      title: Text(note.authorName),
                      subtitle: Text(
                        note.note,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _edit(
                        note.authorId,
                        note.authorName,
                        note.note,
                      ),
                    );
                  },
                ),
    );
  }
}

class _AuthorPicker extends StatefulWidget {
  const _AuthorPicker({required this.authors});

  final List<AuthorChoice> authors;

  @override
  State<_AuthorPicker> createState() => _AuthorPickerState();
}

class _AuthorPickerState extends State<_AuthorPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim().toLowerCase();
    final List<AuthorChoice> shown = query.isEmpty
        ? widget.authors
        : widget.authors
            .where((AuthorChoice a) => a.name.toLowerCase().contains(query))
            .toList(growable: false);
    return AlertDialog(
      title: Text(tr('screen.notes.author.notes.screen.which_author')),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: <Widget>[
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: tr('screen.notes.author.notes.screen.search_name'),
              ),
              onChanged: (String value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (BuildContext context, int index) {
                  final AuthorChoice author = shown[index];
                  return ListTile(
                    dense: true,
                    title: Text(author.name),
                    subtitle: Text(tr(
                        'screen.notes.author.notes.screen.value1_fics',
                        <String, String>{'value1': '${author.workCount}'})),
                    onTap: () => Navigator.of(context).pop(author),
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
      ],
    );
  }
}
