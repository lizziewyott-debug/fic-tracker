/// The help text shown inside the app. Short answers, plain words.
///
/// The words are keys into `assets/i18n/en.json` (`help.start.title`, and so
/// on), so a translation file can show them in another language. English is
/// built in, so every entry reads well even before a language file is read.
library;

import '../i18n/strings.dart';

class HelpEntry {
  const HelpEntry(this.key);

  /// The key body, such as `help.start`. The topic, title and body are read
  /// from it.
  final String key;

  String get topic => L10n.tr('$key.topic');

  String get title => L10n.tr('$key.title');

  String get body => L10n.tr('$key.body');
}

/// Every help entry, in the order the help screen shows them.
const List<HelpEntry> kHelpEntries = <HelpEntry>[
  HelpEntry('help.start'),
  HelpEntry('help.import'),
  HelpEntry('help.reading'),
  HelpEntry('help.backups'),
  HelpEntry('help.devices'),
  HelpEntry('help.tags'),
  HelpEntry('help.safety'),
  HelpEntry('help.privacy'),
  HelpEntry('help.keys'),
  HelpEntry('help.finding'),
  HelpEntry('help.select'),
  HelpEntry('help.copies'),
  HelpEntry('help.plan'),
  HelpEntry('help.related'),
  HelpEntry('help.notes'),
  HelpEntry('help.problems'),
  HelpEntry('help.beta'),
  HelpEntry('help.about'),
];

/// Entries whose topic, title or body contains [text], in the order above.
List<HelpEntry> searchHelp(String text) {
  final String needle = text.trim().toLowerCase();
  if (needle.isEmpty) {
    return kHelpEntries;
  }
  return <HelpEntry>[
    for (final HelpEntry entry in kHelpEntries)
      if (entry.topic.toLowerCase().contains(needle) ||
          entry.title.toLowerCase().contains(needle) ||
          entry.body.toLowerCase().contains(needle))
        entry,
  ];
}
