/// Words I want the reader to show differently. The rule changes the words on
/// the screen only, never the downloaded file or the work on AO3.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/looking/word_replacement_store.dart';
import '../../core/models/work.dart';
import 'work_picker.dart';
import '../../core/i18n/strings.dart';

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
      title: tr(
          'screen.looking.word.replacements.screen.which_words_should_change'),
      label: tr('screen.looking.word.replacements.screen.the_words_to_find'),
    );
    if (from == null || from.trim().isEmpty || !mounted) {
      return;
    }
    final String? to = await _askText(
      title: tr(
          'screen.looking.word.replacements.screen.what_should_the_reader_show_instead'),
      label:
          tr('screen.looking.word.replacements.screen.this_will_replace_them'),
      initial: '',
    );
    if (to == null || !mounted) {
      return;
    }
    final Work? work = await pickWork(
      context,
      title: tr('screen.looking.word.replacements.screen.one_fic_or_every_fic'),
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
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(tr('screen.looking.word.replacements.screen.use_it')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(
              tr('screen.looking.word.replacements.screen.words_to_change'))),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey<String>('add-word-replacement'),
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(tr('screen.looking.word.replacements.screen.add_rule')),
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
                      tr('screen.looking.word.replacements.screen.rule_changes_words_while_you_read'),
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    if (_rules.isEmpty)
                      Text(
                        tr('screen.looking.word.replacements.screen.no_rules_yet'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    for (final WordReplacement rule in _rules)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(tr(
                              'screen.looking.word.replacements.screen.value1_value2',
                              <String, String>{
                                'value1': rule.from,
                                'value2': rule.to
                              })),
                          subtitle: Text(
                            rule.workId == null
                                ? tr(
                                    'screen.looking.word.replacements.screen.every_fic')
                                : (_titles[rule.workId] ??
                                    tr('screen.looking.word.replacements.screen.one_fic')),
                          ),
                          trailing: IconButton(
                            tooltip: tr(
                                'screen.looking.word.replacements.screen.remove_this_rule'),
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
