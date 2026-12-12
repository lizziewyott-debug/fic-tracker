# Translating Fic Tracker

Fic Tracker shows its menus and its help text in English. The English words are
the base: if a language misses a word, that word shows in English. So a
half-finished translation is safe to use.

What reads from the translation file today: 3 of the 58 screens.

- `lib/ui/help/help_screen.dart` (the help pages)
- `lib/ui/main_screens_screen.dart` (the screens list)
- `lib/ui/settings/language_screen.dart`

Still to move: 55 screens, about 760 texts that are English words in the
program. Until they move, a translation shows on those 3 screens only, and
those 760 texts stay in English. Moving one screen means taking its words out of
the code, giving each one a key in `assets/i18n/en.json`, and calling
`context.t('your.key')` where the words were.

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
