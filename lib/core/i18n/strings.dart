/// The words the app shows, in the language I choose.
///
/// English is built in, so the app shows it even before a file is read. A
/// translation is one JSON file in `assets/i18n/`. A key a file does not have
/// falls back to English. A file that is not valid JSON is ignored whole, with
/// a short note, so a bad translation can never stop the app.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../db/dao/settings_dao.dart';
import 'english_strings.dart';
import 'language.dart';

export '../errors/plain_problem.dart';

/// Reads a file of the app's assets. A test passes its own reader.
typedef StringReader = Future<String?> Function(String path);

Future<String?> _readAsset(String path) async {
  try {
    return await rootBundle.loadString(path);
  } on Object {
    return null;
  }
}

class LanguageController extends ChangeNotifier {
  LanguageController({required SettingsDao settings, StringReader? read})
      : _settings = settings,
        _read = read ?? _readAsset;

  /// The settings table key. One short word, so a backup keeps it.
  static const String settingsKey = 'app.language';

  final SettingsDao _settings;
  final StringReader _read;

  String _code = kEnglishCode;
  Map<String, String> _values = const <String, String>{};
  String? _problem;

  String get code => _code;

  Language get language => languageFor(_code) ?? Language(_code, _code, _code);

  /// The words this language has, without the English fallback.
  Map<String, String> get values => Map<String, String>.unmodifiable(_values);

  /// A short note when the file could not be read. Null when all is well.
  String? get problem => _problem;

  /// One word in this language, then English, then the key itself.
  String t(String key) => _values[key] ?? kEnglishStrings[key] ?? key;

  /// Reads the saved language, then its file.
  Future<void> load() async {
    String code = kEnglishCode;
    try {
      code = (await _settings.read(settingsKey)) ?? kEnglishCode;
    } on Object {
      code = kEnglishCode;
    }
    _code = normalizeLanguageCode(code);
    await _readWords();
    notifyListeners();
  }

  /// Saves the choice, then shows it.
  Future<void> select(String code) async {
    final String next = normalizeLanguageCode(code);
    if (next != _code) {
      _code = next;
      await _settings.write(settingsKey, next);
    }
    await _readWords();
    notifyListeners();
  }

  Future<void> _readWords() async {
    _problem = null;
    if (isEnglish(_code)) {
      // English is built in, so there is no file to read.
      _values = const <String, String>{};
      return;
    }
    final String? text = await _read('assets/i18n/$_code.json');
    if (text == null || text.trim().isEmpty) {
      _values = const <String, String>{};
      _problem = 'The language file is missing. English is shown.';
      return;
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is! Map<String, Object?>) {
        throw const FormatException('not an object');
      }
      final Map<String, String> words = <String, String>{};
      for (final MapEntry<String, Object?> entry in decoded.entries) {
        final Object? value = entry.value;
        if (value is String && kStringKeys.contains(entry.key)) {
          words[entry.key] = value;
        }
      }
      _values = words;
    } on Object {
      _values = const <String, String>{};
      _problem = 'The language file could not be read. English is shown.';
    }
  }
}

/// Puts the chosen language above the screens, so a change redraws them.
class L10nScope extends InheritedNotifier<LanguageController> {
  const L10nScope({
    super.key,
    required LanguageController controller,
    required super.child,
  }) : super(notifier: controller);

  static LanguageController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<L10nScope>()?.notifier;
  }

  static LanguageController of(BuildContext context) {
    return maybeOf(context) ?? L10n.controller ?? L10n.fallback;
  }
}

/// The one controller for the whole app.
///
/// A widget should read [L10nScope.of] so it redraws on a change. [tr] is for
/// code with no context, such as the help text.
class L10n {
  static LanguageController? controller;

  /// Used by a test, or by a screen that runs before start-up is done.
  static final LanguageController fallback = _FallbackController();

  static String tr(String key) =>
      controller?.t(key) ?? kEnglishStrings[key] ?? key;
}

/// One word in the chosen language, for any code, screen or not.
///
/// A word can hold `{name}` places; [values] fills them:
///
/// ```dart
/// tr('screen.library.removed', <String, String>{'n': '3'})
/// ```
String tr(String key, [Map<String, String>? values]) {
  final String text = L10n.tr(key);
  if (values == null || values.isEmpty) {
    return text;
  }
  String out = text;
  for (final MapEntry<String, String> entry in values.entries) {
    out = out.replaceAll('{${entry.key}}', entry.value);
  }
  return out;
}

/// An English-only controller, for tests that show a screen with no scope.
class _FallbackController extends LanguageController {
  _FallbackController() : super(settings: _NoSettings());

  @override
  Future<void> load() async {}
}

/// A settings store that keeps nothing, used by the fallback.
class _NoSettings implements SettingsDao {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
