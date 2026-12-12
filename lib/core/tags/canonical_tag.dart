/// AO3's own main tag for a tag name.
///
/// AO3 tag pages show the tag's real name, the names AO3 treats as the same
/// thing, and sometimes the tag that this one means. Fic Tracker reads that
/// page only when I press the button, keeps the answer, and uses it to show the
/// main name. No tag is changed, on AO3 or in my library.
library;

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../db/app_database.dart';
import '../db/dao/settings_dao.dart';
import '../settings/json_map_store.dart';
import '../sync/sync_service.dart';
import 'tag_rules.dart';

/// What AO3 says about a tag name.
class CanonicalTag {
  const CanonicalTag({
    required this.name,
    required this.mainTag,
    this.synonyms = const <String>[],
    required this.readAt,
  });

  /// The name I asked about, as I typed it.
  final String name;

  /// The name AO3 treats as the main one for it.
  final String mainTag;

  /// The other names AO3 treats as the same tag. Kept short on purpose.
  final List<String> synonyms;

  /// When AO3 was read.
  final DateTime readAt;

  /// True when AO3 says another name is the main one.
  bool get isSynonym =>
      TagRules.comparisonKey(mainTag) != TagRules.comparisonKey(name);

  Map<String, Object?> toJson() => <String, Object?>{
        'asked': name,
        'main': mainTag,
        if (synonyms.isNotEmpty) 'synonyms': synonyms,
        'readAt': readAt.toUtc().toIso8601String(),
      };

  static CanonicalTag? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String main = (value['main'] as String?)?.trim() ?? '';
    if (main.isEmpty) {
      return null;
    }
    final Object? list = value['synonyms'];
    return CanonicalTag(
      name: (value['asked'] as String?)?.trim() ?? main,
      mainTag: main,
      synonyms: <String>[
        if (list is List)
          for (final Object? item in list)
            if (item is String && item.trim().isNotEmpty) item.trim(),
      ],
      readAt: DateTime.tryParse(value['readAt'] as String? ?? '')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Reads and keeps AO3's main tag for a name.
class CanonicalTagStore {
  CanonicalTagStore({required AppDatabase database, required SyncService sync})
      : _sync = sync,
        _map = JsonMapStore(SettingsDao.fromAppDatabase(database), cacheKey);

  /// The settings key. One map, so a backup carries it.
  static const String cacheKey = 'tag.canonical';

  /// An answer older than this is read from AO3 again when I ask.
  static const Duration maxAge = Duration(days: 30);

  /// AO3's synonym lists can be very long. Only the first names are kept, so a
  /// setting stays small.
  static const int maxSynonyms = 50;

  final SyncService _sync;
  final JsonMapStore _map;

  /// The saved answer for a name, or null. This never reads AO3.
  Future<CanonicalTag?> cached(String name) async {
    final CanonicalTag? tag = await _saved(name);
    if (tag == null || DateTime.now().difference(tag.readAt) > maxAge) {
      return tag;
    }
    return tag;
  }

  Future<CanonicalTag?> _saved(String name) async {
    final Map<String, Object?> all = await _map.read();
    final Object? value = all[TagRules.comparisonKey(name)];
    return CanonicalTag.fromJson(value);
  }

  /// The saved answer, or one AO3 read when there is none or it is old.
  ///
  /// It goes through the app's AO3 queue: one request at a time, at least 5
  /// seconds apart, and AO3's \"retry later\" is obeyed.
  Future<CanonicalTag> lookup(String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      throw const FormatException('A tag name is needed.');
    }
    final CanonicalTag? saved = await _saved(clean);
    if (saved != null && DateTime.now().difference(saved.readAt) <= maxAge) {
      return saved;
    }
    return refresh(clean);
  }

  /// Reads the tag page now and keeps the answer.
  Future<CanonicalTag> refresh(String name) async {
    final String clean = name.trim();
    final String html = await _sync.readTagPage(clean);
    final CanonicalTag tag = parseCanonicalTag(clean, html);
    final Map<String, Object?> all = await _map.read();
    all[TagRules.comparisonKey(clean)] = tag.toJson();
    await _map.write(all);
    return tag;
  }

  /// Reads AO3's answer out of a tag page.
  ///
  /// AO3 marks a group of names with `div.synonym.listbox.group`. The heading
  /// says either \"Tags with the same meaning:\" (the main tag's own page) or
  /// \"This tag is a synonym of:\" (a page for another name). A page without
  /// either line means the tag is its own main tag.
  static CanonicalTag parseCanonicalTag(
    String askedName,
    String html, {
    DateTime? at,
  }) {
    final Document document = html_parser.parse(html);
    final String pageName = _cleanText(
          document.querySelector('h2.heading')?.text,
        ) ??
        askedName;
    String mainTag = pageName;
    final List<String> synonyms = <String>[];

    for (final Element block
        in document.querySelectorAll('div.synonym.listbox.group')) {
      final String heading = _cleanText(
            block.querySelector('h3.heading')?.text,
          )?.toLowerCase() ??
          '';
      final List<String> names = <String>[
        for (final Element link in block.querySelectorAll('a.tag'))
          if (_cleanText(link.text) != null) _cleanText(link.text)!,
      ];
      if (heading.contains('synonym of')) {
        if (names.isNotEmpty) {
          mainTag = names.first;
        }
      } else {
        synonyms.addAll(names);
      }
    }

    // A page for a name AO3 treats as a synonym can show the line outside a
    // list. Read it there too.
    if (TagRules.comparisonKey(mainTag) == TagRules.comparisonKey(pageName)) {
      for (final Element heading in document.querySelectorAll('h3.heading')) {
        final String text = _cleanText(heading.text)?.toLowerCase() ?? '';
        if (!text.contains('synonym of')) {
          continue;
        }
        final Element? link = heading.parent?.querySelector('a.tag');
        final String? name = _cleanText(link?.text);
        if (name != null) {
          mainTag = name;
        }
        break;
      }
    }

    final List<String> kept = <String>[];
    final Set<String> seen = <String>{TagRules.comparisonKey(askedName)};
    for (final String name in <String>[mainTag, ...synonyms]) {
      if (seen.add(TagRules.comparisonKey(name))) {
        kept.add(name);
      }
      if (kept.length >= maxSynonyms) {
        break;
      }
    }
    return CanonicalTag(
      name: askedName,
      mainTag: mainTag,
      synonyms: kept,
      readAt: at ?? DateTime.now(),
    );
  }

  static String? _cleanText(String? text) {
    if (text == null) {
      return null;
    }
    final String clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.isEmpty ? null : clean;
  }

  /// True when the settings line can be read, for a test or a repair.
  static bool looksLikeJson(String text) {
    try {
      return jsonDecode(text) is Map;
    } on FormatException {
      return false;
    }
  }
}
