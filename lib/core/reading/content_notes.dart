/// My own private notes about what a fic contains, such as "Sad ending".
///
/// They live in one settings key, so a backup carries them and the database
/// does not change. They stay on this device: nothing is sent to AO3 and no
/// fic is changed.
library;

import '../db/dao/settings_dao.dart';
import '../settings/json_map_store.dart';

class ContentNotes {
  ContentNotes(SettingsDao settings)
      : _settings = settings,
        _map = JsonMapStore(settings, key);

  /// The settings key. One map, from fic id to a short list of notes.
  static const String key = 'reading.content_notes';

  /// The switch that shows these notes on a reading list.
  static const String showKey = 'reading.show_content_notes';

  /// A fic keeps a short list, so the key stays small.
  static const int maxNotes = 20;

  /// One note is one short line.
  static const int maxLength = 60;

  /// The notes offered as chips. I can also type my own.
  static const List<String> presets = <String>[
    'Sad ending',
    'Happy ending',
    'Open ending',
    'Major character death',
    'Slow burn',
    'Fast burn',
    'Love triangle',
    'Cheating',
    'Age gap',
    'Hurt/comfort',
    'Fluff',
    'Angst',
    'Dark themes',
    'Non-linear',
  ];

  final SettingsDao _settings;
  final JsonMapStore _map;

  /// The notes on one fic, in the order I saved them.
  Future<List<String>> forWork(int workId) async {
    final Map<String, Object?> all = await _map.read();
    return _readList(all['$workId']);
  }

  /// Every fic that has a note.
  Future<Map<int, List<String>>> all() async {
    final Map<String, Object?> raw = await _map.read();
    final Map<int, List<String>> out = <int, List<String>>{};
    for (final MapEntry<String, Object?> entry in raw.entries) {
      final int? id = int.tryParse(entry.key);
      if (id == null) {
        continue;
      }
      final List<String> notes = _readList(entry.value);
      if (notes.isNotEmpty) {
        out[id] = notes;
      }
    }
    return out;
  }

  /// Saves the notes for one fic. Empty lines are dropped, a repeated note is
  /// kept once, and the list stops at [maxNotes].
  Future<void> save(int workId, List<String> notes) async {
    final List<String> clean = <String>[];
    for (final String raw in notes) {
      final String text = raw.trim();
      if (text.isEmpty) {
        continue;
      }
      final String short =
          text.length > maxLength ? text.substring(0, maxLength) : text;
      final bool there = clean.any(
        (String note) => note.toLowerCase() == short.toLowerCase(),
      );
      if (!there) {
        clean.add(short);
      }
      if (clean.length >= maxNotes) {
        break;
      }
    }
    if (clean.isEmpty) {
      await clear(workId);
      return;
    }
    await _map.put('$workId', clean);
  }

  /// Removes every note from one fic.
  Future<void> clear(int workId) => _map.remove('$workId');

  /// True when the notes show under the title on a reading list.
  Future<bool> showOnLists() async =>
      (await _settings.readBool(showKey)) ?? false;

  Future<void> setShowOnLists(bool value) =>
      _settings.writeBool(showKey, value);

  /// Drops notes for fics that are gone from the library for good.
  ///
  /// The caller passes every fic that still exists, including the fics in the
  /// trash, so a fic in the trash keeps its notes.
  Future<void> prune(Set<int> liveIds) => _map.prune(liveIds);

  /// One short line for a reading list: "Sad ending, Slow burn".
  static String line(List<String> notes) {
    final String text = notes
        .map((String note) => note.trim())
        .where((String note) => note.isNotEmpty)
        .join(', ');
    return text.length <= 120 ? text : '${text.substring(0, 117)}…';
  }

  static List<String> _readList(Object? value) {
    if (value is List) {
      return <String>[
        for (final Object? item in value)
          if (item is String && item.trim().isNotEmpty) item.trim(),
      ];
    }
    if (value is String && value.trim().isNotEmpty) {
      return <String>[value.trim()];
    }
    return const <String>[];
  }
}
