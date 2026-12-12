/// Help inside the app: short answers, searchable, no network needed.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/help/faq.dart';
import '../../core/i18n/strings.dart';
import '../../theme/palettes.dart';

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (BuildContext _) => const HelpScreen()));

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    // Reading the scope here redraws the help when the language changes.
    final LanguageController words = L10nScope.of(context);
    final List<HelpEntry> entries = searchHelp(_text);
    return Scaffold(
      appBar: AppBar(title: Text(words.t('help.title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('help-search'),
            decoration: InputDecoration(
              labelText: words.t('help.search'),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (String value) => setState(() => _text = value),
          ),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(words.t('help.empty'),
                  style: TextStyle(color: palette.mutedText)),
            ),
          for (final HelpEntry entry in entries) ...<Widget>[
            Card(
              color: palette.surface,
              margin: const EdgeInsets.only(bottom: 10),
              child: ExpansionTile(
                key: ValueKey<String>('help-${entry.topic}'),
                title: Text(entry.title,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                subtitle: Text(entry.topic,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: palette.mutedText)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: <Widget>[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(entry.body, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            words.t('help.unofficial'),
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ],
      ),
    );
  }
}
