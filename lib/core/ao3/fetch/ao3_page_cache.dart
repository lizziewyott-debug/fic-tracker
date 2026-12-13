/// Pages already read, so the app does not ask AO3 for them again.
///
/// Only a normal page is kept. A challenge, a block, a rate limit and a missing
/// page are never kept. A saved page is used for a short time, so a fic that
/// changed a moment ago is still seen on the next sync.
library;

import 'dart:collection';

class Ao3PageCache {
  Ao3PageCache({
    this.ttl = const Duration(minutes: 15),
    this.maxEntries = 120,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// How long a saved page may be used.
  final Duration ttl;

  /// The most pages kept. The oldest goes first.
  final int maxEntries;

  final DateTime Function() _clock;
  final LinkedHashMap<String, _SavedPage> _pages =
      LinkedHashMap<String, _SavedPage>();

  int get length => _pages.length;

  /// The page saved for [uri], or null when it is missing or too old.
  String? get(Uri uri) {
    final String key = uri.toString();
    final _SavedPage? saved = _pages[key];
    if (saved == null) {
      return null;
    }
    if (_clock().difference(saved.at) > ttl) {
      _pages.remove(key);
      return null;
    }
    // A used page moves to the end, so the least used page goes first.
    _pages.remove(key);
    _pages[key] = saved;
    return saved.body;
  }

  /// Keeps one normal page.
  void put(Uri uri, String body) {
    if (maxEntries <= 0) {
      return;
    }
    final String key = uri.toString();
    _pages.remove(key);
    _pages[key] = _SavedPage(body: body, at: _clock());
    while (_pages.length > maxEntries) {
      _pages.remove(_pages.keys.first);
    }
  }

  /// Forget everything, for example before a manual connection check.
  void clear() => _pages.clear();
}

class _SavedPage {
  const _SavedPage({required this.body, required this.at});

  final String body;
  final DateTime at;
}
