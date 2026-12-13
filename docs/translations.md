# Translating Fic Tracker

Fic Tracker shows its menus and its help text in English. The English words are
the base: if a language misses a word, that word shows in English. So a
half-finished translation is safe to use.

What reads from the translation file today: all 58 screens.

Every word a screen shows comes from `assets/i18n/en.json`: buttons, titles,
notes, tooltips, messages and the words beside a value. A screen calls
`tr('screen.<file>.<words>')` where the English words used to be. A word with a
value inside, such as "3 fics", holds a place instead:

```dart
tr('screen.library...3_fics', <String, String>{'value1': '3'})
```

and the file holds `"{value1} fics"`. The place names are the same in every
language, so a translator moves them but does not rename them.

`lib/core/i18n/strings.dart` holds `tr()`. It needs no `BuildContext`, so a
small helper function can use it too. The language is chosen once for the whole
app.

`tool/extract_strings.py` moved the words that were in the code. It reads the
screens, writes the keys into `en.json` and puts `tr()` where the words were.
Run it after you add an English sentence to a screen:

```
python3 tool/extract_strings.py
python3 tool/generate_strings.py
python3 tool/fix_consts.py      # only if the analyzer asks for it
dart fix --apply
dart format lib test
```

The key is made from the file name and the first words of the English, so a key
is easy to find and stays the same when the meaning stays the same. Two screens
that use the same English word share one key.

## Which languages are complete

| Language | Code | State |
| --- | --- | --- |
| English | `en` | Complete, and the base |

Only English ships for now. A language is added when its file is complete.

## Add a language

1. Copy `assets/i18n/en.json` to `assets/i18n/<code>.json`. The code is the
   language tag, such as `de`, `fr` or `pt-BR`.
2. Translate only the values on the right of each colon. Keep every key on the
   left exactly as it is, and keep the order.
3. Keep these words as they are: `AO3`, `Fic Tracker`, `EPUB`, `PDF`, `CSV`,
   `Excel`, URLs, and the file names.
4. Keep the same meaning in `help.*` bodies. Do not add advice of your own.
5. Add your language to `lib/core/i18n/language.dart` in `kLanguages`, with its
   English name and its own name:

   ```dart
   const List<Language> kLanguages = <Language>[
     Language(kEnglishCode, 'English', 'English', complete: true),
     Language('de', 'German', 'Deutsch'),
   ];
   ```

6. Add the file to `pubspec.yaml` under `flutter: assets:` if the folder is not
   listed there yet.
7. Run the checks: `flutter test test/i18n_test.dart`. The test reads
   `assets/i18n/en.json`, checks JSON syntax, and checks that your file uses
   only keys that exist.
8. Open a pull request on GitHub. Say which words you were unsure about.

If a file is not valid JSON, the app ignores it whole and shows English. The
Language screen then says the file could not be read.

## Change an English word

Change `assets/i18n/en.json`, then run:

```
python3 tool/generate_strings.py
```

This writes `lib/core/i18n/english_strings.dart`, which is what the app shows
for English. A test fails if the two files disagree, so they cannot drift.
