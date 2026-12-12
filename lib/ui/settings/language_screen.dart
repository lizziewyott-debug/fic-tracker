/// The language of the menus and the help text.
///
/// English is the base language and is always complete. A translation file
/// that misses a word shows the English word, so a half-finished file is safe.
/// The way to add a language is written on this screen and in the repository.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/language.dart';
import '../../core/i18n/strings.dart';

class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const LanguageScreen()));

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  bool _busy = false;

  Future<void> _choose(Language language) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    await L10nScope.of(context).select(language.code);
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final LanguageController words = L10nScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(words.t('language.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Text(
            words.t('language.intro'),
            style: theme.textTheme.bodyMedium,
          ),
          if (words.problem != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              words.problem!,
              key: const ValueKey<String>('language-problem'),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          for (final Language language in kLanguages)
            Card(
              key: ValueKey<String>('language-${language.code}'),
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: Icon(
                  language.code == words.code
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(language.nativeName),
                subtitle: Text(
                  <String>[
                    if (language.englishName != language.nativeName)
                      language.englishName,
                    language.code,
                    language.complete
                        ? words.t('language.complete')
                        : words.t('language.partial'),
                    if (language.code == words.code)
                      words.t('language.current'),
                  ].join(' · '),
                ),
                onTap: _busy ? null : () => _choose(language),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            words.t('language.contribute'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          Text(
            words.t('language.contributeSteps'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          SelectableText(
            'docs/translations.md',
            key: const ValueKey<String>('language-guide-path'),
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
