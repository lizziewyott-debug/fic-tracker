/// The offline dictionary: a word, a few forms, and the real asset.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/reader/dictionary.dart';
import 'package:flutter_test/flutter_test.dart';

const String _small = '''
{
  "version": 1,
  "source": "Open English WordNet 2025",
  "license": "CC BY 4.0",
  "words": {
    "story": [
      {"p": "noun", "d": ["a piece of fiction that narrates events"], "e": ["he writes stories"]}
    ],
    "able": [
      {"p": "adjective", "d": ["having the means or skill to do something"], "e": []}
    ]
  }
}
''';

OfflineDictionary dictionary() => OfflineDictionary(
      load: (String path) async =>
          path == OfflineDictionary.assetPath ? _small : null,
    );

void main() {
  test('a common word has its definitions', () async {
    final DictionaryEntry? entry = await dictionary().lookup('story');
    expect(entry, isNotNull);
    expect(entry!.senses.first.definitions.first, contains('fiction'));
    expect(entry.senses.first.examples, contains('he writes stories'));
  });

  test('capitals, punctuation and simple forms still find the word', () async {
    final OfflineDictionary book = dictionary();
    expect((await book.lookup('  Able! '))!.word, 'able');
    expect((await book.lookup('Stories'))!.word, 'story');
    expect((await book.lookup("story's"))!.word, 'story');
  });

  test('a word that is not in the small dictionary is not guessed', () async {
    expect(await dictionary().lookup('zzzznotaword'), isNull);
    expect(await dictionary().lookup('!!!'), isNull);
  });

  test('a missing or damaged asset only makes the lookup empty', () async {
    final OfflineDictionary missing = OfflineDictionary(
      load: (String _) async => null,
    );
    expect(await missing.isAvailable, isFalse);
    expect(await missing.lookup('story'), isNull);

    final OfflineDictionary broken = OfflineDictionary(
      load: (String _) async => 'not json',
    );
    expect(await broken.isAvailable, isFalse);
    expect(await broken.lookup('story'), isNull);
  });

  test('the real asset holds common words and its credit', () async {
    final File file = File('assets/dictionary/en.json');
    expect(file.existsSync(), isTrue);
    final Map<String, Object?> data =
        jsonDecode(await file.readAsString()) as Map<String, Object?>;

    expect(data['source'], 'Open English WordNet 2025');
    expect('${data['license']}', 'CC BY 4.0');
    expect('${data['credit']}', contains('Open English WordNet'));
    final Map<String, Object?> words = data['words']! as Map<String, Object?>;
    expect(words.length, greaterThan(10000));
    expect(words.containsKey('story'), isTrue);
    expect(words.containsKey('love'), isTrue);
  });
}
