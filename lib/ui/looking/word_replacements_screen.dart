/// Words I want the reader to show differently. The rule changes the words on
/// the screen only, never the downloaded file or the work on AO3.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/looking/word_replacement_store.dart';
import '../../core/models/work.dart';
import 'work_picker.dart';

class WordReplacementsScreen extends StatefulWidget {
  const WordReplacementsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const WordReplacementsScreen(),
      ),
    );
  }

  @override
  State<WordReplacementsScreen> createState() => _WordReplacementsScreenState();
}

class _WordReplacementsScreenState extends State<WordReplacementsScreen> {
  late WordReplacementStore _store;
  List<WordReplacement> _rules = const <WordReplacement>[];
  Map<int, String> _titles = const <int, String>{};
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store =
        WordReplacementStore.fromAppDatabase(AppScope.of(context).database);
    _load();
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<WordReplacement> rules = await _store.all();
    final List<Work> works = await scope.workDao.all();
    if (!mounted) {
      return;
    }
    setState(() {
      _rules = rules;
      _titles = <int, String>{
        for (final Work work in works)
          if (work.id != null) work.id!: work.title,
      };
      _loading = false;
    });
  }

  Future<void> _add() async {
    final String? from = await _askText(
      title: 'Which words should change?',
      label: 'The words to find',
    );
    if (from == null || from.trim().isEmpty || !mounted) {
      return;
    }
    final String? to = await _askText(
      title: 'What should the reader show instead?',
      label: 'This will replace them',
      initial: '',
    );
    if (to == null || !mounted) {
      return;
    }
    final Work? work = await pickWork(
      context,
      title: 'One work, or every work?',
    );
    await _store.add(
      WordReplacement(from: from, to: to, workId: work?.id),
    );
    await _load();
  }

  Future<String?> _askText({
    required String title,
    required String label,
    String? initial,
  }) {
    final TextEditingController controller =
        TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Use it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Words to change')),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey<String>('add-word-replacement'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add a rule'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  children: <Widget>[
                    Text(
                      'A rule changes words while you read. It does not touch '
                      'the saved story or anything on AO3.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_rules.isEmpty)
                      Text(
                        'No rules yet.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    for (final WordReplacement rule in _rules)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text('${rule.from}  ->  ${rule.to}'),
                          subtitle: Text(
                            rule.workId == null
                                ? 'Every work'
                                : (_titles[rule.workId] ?? 'One work'),
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove this rule',
                            onPressed: () async {
                              if (rule.id != null) {
                                await _store.remove(rule.id!);
                                await _load();
                              }
                            },
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
