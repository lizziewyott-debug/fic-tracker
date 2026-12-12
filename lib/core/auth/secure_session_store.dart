/// Saves the AO3 session in encrypted storage.
///
/// Android: Keystore-backed encrypted preferences.
/// Windows: DPAPI, so only this Windows account can read the value.
///
/// Only the AO3 cookie and the user name are kept. The AO3 password is never
/// read by the app and never stored, and the session never goes into the
/// library, a backup, a sync file or a log.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../profiles/profile_store.dart';

import 'session.dart';

/// The few storage calls this file needs.
///
/// A test can pass a fake, so the tests never touch the real Keystore or DPAPI.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// The real storage: Windows encryption, Android secure storage.
class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  const FlutterSecureKeyValueStore(
      [this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// The key prefix for one profile's AO3 session.
///
/// The first profile keeps no prefix, because that is the key 1.0.0 wrote and
/// an update must not ask the person to sign in again. Every other profile gets
/// a prefix of its own, so two AO3 accounts never share a cookie.
String sessionNamespaceFor(String profileId) =>
    profileId == ProfileStore.firstId ? '' : 'profile.$profileId';

/// Keeps one AO3 session in encrypted storage.
class SecureSessionStore implements SessionStore {
  SecureSessionStore({SecureKeyValueStore? storage, this.namespace = ''})
      : _storage = storage ?? const FlutterSecureKeyValueStore();

  final SecureKeyValueStore _storage;

  /// A prefix that keeps one profile's session apart from another's. Empty for
  /// the profile the app always had, so its saved session still opens.
  final String namespace;

  String get _cookieKey => namespace.isEmpty
      ? 'ao3.session.cookie'
      : '$namespace.ao3.session.cookie';
  String get _usernameKey => namespace.isEmpty
      ? 'ao3.session.username'
      : '$namespace.ao3.session.username';
  String get _savedAtKey => namespace.isEmpty
      ? 'ao3.session.savedAt'
      : '$namespace.ao3.session.savedAt';
  String get _checkedAtKey => namespace.isEmpty
      ? 'ao3.session.checkedAt'
      : '$namespace.ao3.session.checkedAt';

  /// The saved session, or null when there is none or it cannot be read.
  ///
  /// A value that cannot be read means "sign in again", not a crash.
  @override
  Future<Ao3Session?> load() async {
    try {
      final String? cookie = await _storage.read(_cookieKey);
      if (cookie == null || cookie.trim().isEmpty) {
        return null;
      }
      final String? username = await _storage.read(_usernameKey);
      final String? savedAt = await _storage.read(_savedAtKey);
      final String? checkedAt = await _storage.read(_checkedAtKey);
      return Ao3Session(
        cookie: cookie,
        username:
            (username == null || username.trim().isEmpty) ? null : username,
        savedAt: savedAt == null ? null : DateTime.tryParse(savedAt),
        lastCheckedAt: checkedAt == null ? null : DateTime.tryParse(checkedAt),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> save(Ao3Session session) async {
    if (!session.isSignedIn) {
      throw ArgumentError('Cannot save an empty AO3 session.');
    }
    await _storage.write(_cookieKey, session.cookie);
    final String? username = session.username;
    if (username == null || username.isEmpty) {
      await _storage.delete(_usernameKey);
    } else {
      await _storage.write(_usernameKey, username);
    }
    final DateTime savedAt = session.savedAt ?? DateTime.now();
    await _storage.write(_savedAtKey, savedAt.toUtc().toIso8601String());
    final DateTime? checkedAt = session.lastCheckedAt;
    if (checkedAt == null) {
      await _storage.delete(_checkedAtKey);
    } else {
      await _storage.write(_checkedAtKey, checkedAt.toUtc().toIso8601String());
    }
  }

  /// Sign Out: the saved session is deleted for good.
  @override
  Future<void> clear() async {
    for (final String key in <String>[
      _cookieKey,
      _usernameKey,
      _savedAtKey,
      _checkedAtKey,
    ]) {
      try {
        await _storage.delete(key);
      } on Object {
        // A key that is already gone is not a problem.
      }
    }
  }
}
