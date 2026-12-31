/// What's new after an update, and the memory of what I have already seen.
///
/// The notes are plain words kept in the translation files. The seen version
/// stays on this device, so a shared backup never hides the notes on another
/// device.
library;

import '../db/dao/settings_dao.dart';
import '../i18n/strings.dart';

/// The settings key that remembers the last version whose notes I saw.
const String kWhatsNewSeenKey = 'updates.whatsNewSeenVersion';

/// One release and its notes.
class ReleaseNote {
  const ReleaseNote({
    required this.version,
    required this.date,
    required this.title,
    required this.items,
  });

  final String version;
  final String date;
  final String title;
  final List<String> items;

  bool get hasItems => items.isNotEmpty;
}

String _cleanVersion(String version) {
  final String text = version.trim();
  final int plus = text.indexOf('+');
  return (plus < 0 ? text : text.substring(0, plus)).trim();
}

/// Every release this build knows about, newest first.
List<ReleaseNote> releaseNotes() => <ReleaseNote>[
      ReleaseNote(
        version: '1.6.1',
        date: tr('whats_new.1_6_1.date'),
        title: tr('whats_new.1_6_1.title'),
        items: <String>[
          tr('whats_new.1_6_1.item_1'),
          tr('whats_new.1_6_1.item_2'),
          tr('whats_new.1_6_1.item_3'),
          tr('whats_new.1_6_1.item_4'),
          tr('whats_new.1_6_1.item_5'),
        ],
      ),
      ReleaseNote(
        version: '1.6.0',
        date: tr('whats_new.1_6_0.date'),
        title: tr('whats_new.1_6_0.title'),
        items: <String>[
          tr('whats_new.1_6_0.item_1'),
          tr('whats_new.1_6_0.item_2'),
          tr('whats_new.1_6_0.item_3'),
          tr('whats_new.1_6_0.item_4'),
          tr('whats_new.1_6_0.item_5'),
          tr('whats_new.1_6_0.item_6'),
        ],
      ),
      ReleaseNote(
        version: '1.5.0',
        date: tr('whats_new.1_5_0.date'),
        title: tr('whats_new.1_5_0.title'),
        items: <String>[
          tr('whats_new.1_5_0.item_1'),
          tr('whats_new.1_5_0.item_2'),
          tr('whats_new.1_5_0.item_3'),
          tr('whats_new.1_5_0.item_4'),
          tr('whats_new.1_5_0.item_5'),
          tr('whats_new.1_5_0.item_6'),
          tr('whats_new.1_5_0.item_7'),
        ],
      ),
      ReleaseNote(
        version: '1.4.0',
        date: tr('whats_new.1_4_0.date'),
        title: tr('whats_new.1_4_0.title'),
        items: <String>[
          tr('whats_new.1_4_0.item_1'),
          tr('whats_new.1_4_0.item_2'),
          tr('whats_new.1_4_0.item_3'),
        ],
      ),
    ];

/// The notes for [version], or null when this build has none for it.
ReleaseNote? releaseNoteFor(String version) {
  final String want = _cleanVersion(version);
  for (final ReleaseNote note in releaseNotes()) {
    if (_cleanVersion(note.version) == want) {
      return note;
    }
  }
  return null;
}

/// The notes shown when opening "What's new": the notes for [version] when
/// known, and otherwise the newest notes this build has.
List<ReleaseNote> releaseNotesFor(String version) {
  final ReleaseNote? exact = releaseNoteFor(version);
  if (exact != null) {
    return <ReleaseNote>[exact];
  }
  final List<ReleaseNote> all = releaseNotes();
  return all.isEmpty ? const <ReleaseNote>[] : <ReleaseNote>[all.first];
}

/// Remembers which version's notes were already shown.
class WhatsNewStore {
  WhatsNewStore(this._settings);

  final SettingsDao _settings;

  /// True when this version's notes should open by themselves.
  ///
  /// An earlier recorded version that differs shows the notes. When there is
  /// no record yet, an existing library or saved setting means this is an
  /// update from an older copy, so the notes show once. A truly fresh install
  /// records the version quietly.
  Future<bool> shouldShowAfterUpdate(
    String currentVersion, {
    bool hasLibrary = false,
  }) async {
    final Map<String, String> all;
    try {
      all = await _settings.readAll();
    } on Object {
      return false;
    }
    final String current = _cleanVersion(currentVersion);
    final String? seen = all[kWhatsNewSeenKey];
    if (seen == null || seen.trim().isEmpty) {
      final bool usedBefore = hasLibrary ||
          all.entries.any((MapEntry<String, String> entry) =>
              !entry.key.startsWith('updates.') &&
              entry.value.trim().isNotEmpty);
      if (!usedBefore) {
        await markSeen(current);
        return false;
      }
      return true;
    }
    return _cleanVersion(seen) != current;
  }

  Future<void> markSeen(String version) async {
    try {
      await _settings.write(kWhatsNewSeenKey, _cleanVersion(version));
    } on Object {
      // A note that cannot be saved still leaves the app working.
    }
  }
}
