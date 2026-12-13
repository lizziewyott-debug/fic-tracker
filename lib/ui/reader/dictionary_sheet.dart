/// The offline word look-up: a sheet that opens from a selection in the reader.
///
/// The dictionary is an asset of the app. The word is never sent anywhere, and
/// the sheet says so, with the credit for the data.
library;

import 'package:flutter/material.dart';

import '../../core/reader/dictionary.dart';
import '../../core/i18n/strings.dart';

Future<void> showDictionarySheet(BuildContext context, String selected) {
  final String word = OfflineDictionary.normalize(selected);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => _DictionarySheet(
      word: word,
      dictionary: OfflineDictionary(),
    ),
  );
}

class _DictionarySheet extends StatefulWidget {
  const _DictionarySheet({required this.word, required this.dictionary});

  final String word;
  final OfflineDictionary dictionary;

  @override
  State<_DictionarySheet> createState() => _DictionarySheetState();
}

class _DictionarySheetState extends State<_DictionarySheet> {
  late final Future<DictionaryEntry?> _lookup =
      widget.dictionary.lookup(widget.word);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: FutureBuilder<DictionaryEntry?>(
            future: _lookup,
            builder: (BuildContext context,
                AsyncSnapshot<DictionaryEntry?> snapshot) {
              final DictionaryEntry? entry = snapshot.data;
              return ListView(
                shrinkWrap: true,
                children: <Widget>[
                  Text(
                    widget.word.isEmpty
                        ? tr('screen.reader.dictionary.sheet.look_up_word')
                        : widget.word,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('screen.reader.dictionary.sheet.from_the_dictionary_on_this_device'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  if (snapshot.connectionState != ConnectionState.done)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (entry == null || entry.isEmpty)
                    Text(
                      widget.word.isEmpty
                          ? tr(
                              'screen.reader.dictionary.sheet.select_one_word_in_the_story')
                          : tr(
                              'screen.reader.dictionary.sheet.this_small_dictionary_does_not_have'),
                      style: theme.textTheme.bodyMedium,
                    )
                  else
                    for (final DictionarySense sense
                        in entry.senses) ...<Widget>[
                      if (sense.partOfSpeech.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            sense.partOfSpeech,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      for (int i = 0; i < sense.definitions.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            tr(
                                'screen.reader.dictionary.sheet.value1_value2',
                                <String, String>{
                                  'value1': '${i + 1}',
                                  'value2': sense.definitions[i]
                                }),
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                      for (final String example in sense.examples)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, left: 10),
                          child: Text(
                            '“$example”',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontStyle: FontStyle.italic,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  const SizedBox(height: 16),
                  Text(
                    OfflineDictionary.credit,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
