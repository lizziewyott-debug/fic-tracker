/// A small offline dictionary, for a word I select while reading.
///
/// The data is one asset of the app, so a lookup never uses the network and
/// never sends the word anywhere. It comes from Open English WordNet 2025
/// (CC BY 4.0); the credit is shown on the Look up sheet and in the notices.
///
/// The file holds the words people read most often. A rarer word gets a plain
/// "not in this small dictionary" answer, not a wrong guess.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Reads one asset. A test passes its own reader.
typedef DictionaryLoader = Future<String?> Function(String path);

Future<String?> _readAsset(String path) async {
  try {
    return await rootBundle.loadString(path);
  } on Object {
    return null;
  }
}

class DictionarySense {
  const DictionarySense({
    required this.partOfSpeech,
    required this.definitions,
    this.examples = const <String>[],
  });

  final String partOfSpeech;
  final List<String> definitions;
  final List<String> examples;
}

class DictionaryEntry {
  const DictionaryEntry({required this.word, required this.senses});

  final String word;
  final List<DictionarySense> senses;

  bool get isEmpty => senses.isEmpty;
}

class OfflineDictionary {
  OfflineDictionary({DictionaryLoader? load, this.maxSenses = 4})
      : _load = load ?? _readAsset;

  static const String assetPath = 'assets/dictionary/en.json';

  static const String credit =
      'Definitions from Open English WordNet 2025 (en-word.net), CC BY 4.0.';

  final DictionaryLoader _load;
  final int maxSenses;

  Map<String, List<DictionarySense>>? _words;
  bool _tried = false;

  /// True when the data could be read.
  Future<bool> get isAvailable async {
    await _ensureLoaded();
    return _words != null && _words!.isNotEmpty;
  }

  /// Looks a word up. [raw] may have punctuation, capitals or a plural ending.
  Future<DictionaryEntry?> lookup(String raw) async {
    final String word = normalize(raw);
    if (word.isEmpty) {
      return null;
    }
    await _ensureLoaded();
    final Map<String, List<DictionarySense>>? words = _words;
    if (words == null) {
      return null;
    }
    for (final String form in formsOf(word)) {
      final List<DictionarySense>? senses = words[form];
      if (senses != null && senses.isNotEmpty) {
        return DictionaryEntry(
          word: form,
          senses: senses.take(maxSenses).toList(),
        );
      }
    }
    return null;
  }

  /// The plain word: lower case, no punctuation around it.
  static String normalize(String raw) {
    final String lower = raw.toLowerCase().trim();
    final String trimmed = lower.replaceAll(RegExp(r"^[^a-z]+|[^a-z']+$"), '');
    return trimmed.replaceAll(RegExp(r"'s$"), '');
  }

  /// The word, then a few simple forms, so "stories" finds "story".
  static List<String> formsOf(String word) {
    final List<String> forms = <String>[word];
    if (word.endsWith('ies') && word.length > 4) {
      forms.add('${word.substring(0, word.length - 3)}y');
    }
    if (word.endsWith('ves') && word.length > 4) {
      forms.add('${word.substring(0, word.length - 3)}f');
    }
    if (word.endsWith('es') && word.length > 3) {
      forms.add(word.substring(0, word.length - 2));
    }
    if (word.endsWith('s') && word.length > 3) {
      forms.add(word.substring(0, word.length - 1));
    }
    if (word.endsWith('ed') && word.length > 4) {
      forms.add(word.substring(0, word.length - 2));
      forms.add(word.substring(0, word.length - 1));
    }
    if (word.endsWith('ing') && word.length > 5) {
      forms.add(word.substring(0, word.length - 3));
      forms.add(word.substring(0, word.length - 4));
    }
    return forms;
  }

  Future<void> _ensureLoaded() async {
    if (_tried) {
      return;
    }
    _tried = true;
    final String? text = await _load(assetPath);
    if (text == null || text.trim().isEmpty) {
      return;
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) {
        return;
      }
      final Object? rawWords = decoded['words'];
      if (rawWords is! Map<String, Object?>) {
        return;
      }
      final Map<String, List<DictionarySense>> words =
          <String, List<DictionarySense>>{};
      for (final MapEntry<String, Object?> entry in rawWords.entries) {
        final Object? senses = entry.value;
        if (senses is! List) {
          continue;
        }
        final List<DictionarySense> parsed = <DictionarySense>[];
        for (final Object? sense in senses) {
          if (sense is! Map) {
            continue;
          }
          final Object? defs = sense['d'];
          final Object? examples = sense['e'];
          parsed.add(DictionarySense(
            partOfSpeech: '${sense['p'] ?? ''}',
            definitions: <String>[
              if (defs is List)
                for (final Object? def in defs)
                  if (def is String && def.trim().isNotEmpty) def.trim(),
            ],
            examples: <String>[
              if (examples is List)
                for (final Object? example in examples)
                  if (example is String && example.trim().isNotEmpty)
                    example.trim(),
            ],
          ));
        }
        if (parsed.isNotEmpty) {
          words[entry.key] = parsed;
        }
      }
      _words = words;
    } on Object {
      // A damaged asset means the lookup says it is not available. It never
      // stops the reader from opening.
    }
  }
}
