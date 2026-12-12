/// The languages the app can show.
///
/// English is the base language and is always complete. A new language is one
/// more [Language] here plus a file in `assets/i18n/`. A word a translation
/// does not have yet shows the English word, so a half-finished file is safe.
library;

const String kEnglishCode = 'en';

class Language {
  const Language(
    this.code,
    this.englishName,
    this.nativeName, {
    this.complete = false,
  });

  /// The file name, without `.json`, such as `en` or `de`.
  final String code;

  /// The name in English, for the list around it.
  final String englishName;

  /// The name in the language itself, for the picker.
  final String nativeName;

  /// True when every English key has a word in this language.
  final bool complete;

  String get assetPath => 'assets/i18n/$code.json';
}

/// Every language that ships in this build. English only, for now.
const List<Language> kLanguages = <Language>[
  Language(kEnglishCode, 'English', 'English', complete: true),
];

Language? languageFor(Object? code) {
  final String text = code?.toString().trim() ?? '';
  for (final Language language in kLanguages) {
    if (language.code == text) {
      return language;
    }
  }
  return null;
}

/// True only for English. A code that is not in the list is not English: it
/// may be a translation file that is on its way.
bool isEnglish(Object? code) => code == null || code.toString() == kEnglishCode;

final RegExp _codePattern = RegExp(r'^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$');

/// A safe language code from a saved value.
///
/// A short tag such as `en`, `de` or `pt-BR` is kept. Anything else becomes
/// English, so a damaged setting can never point at a missing file.
String normalizeLanguageCode(Object? value) {
  final String text = value?.toString().trim() ?? '';
  return _codePattern.hasMatch(text) ? text : kEnglishCode;
}
