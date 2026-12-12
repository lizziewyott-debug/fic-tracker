/// Tests for the encrypted AO3 session storage.
///
/// A fake in-memory store stands in for Keystore and DPAPI, so the tests never
/// touch real device storage.
library;

import 'package:fic_tracker/core/auth/secure_session_store.dart';
import 'package:fic_tracker/core/auth/session.dart';
import 'package:fic_tracker/app_runtime.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool throwOnRead = false;

  @override
  Future<String?> read(String key) async {
    if (throwOnRead) {
      throw StateError('storage is unreadable');
    }
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

void main() {
  late _MemoryStore storage;
  late SecureSessionStore store;

  setUp(() {
    storage = _MemoryStore();
    store = SecureSessionStore(storage: storage);
  });

  // 1.0.0 saved the session under a key with no prefix. The first profile must
  // keep that key, or an update would ask the person to sign in again.
  test('the first profile keeps the key 1.0.0 wrote', () async {
    expect(sessionNamespaceFor(ProfileStore.firstId), '');
    expect(sessionNamespaceFor('second-library'), 'profile.second-library');

    storage.values['ao3.session.cookie'] = '_otwarchive_session=old';
    final SecureSessionStore first = SecureSessionStore(storage: storage);
    expect((await first.load())?.cookie, '_otwarchive_session=old');

    // The app builds its store with this helper, so the wiring is checked too.
    final SecureSessionStore fromApp = secureSessionStoreFor(
      Profile(
          id: ProfileStore.firstId,
          name: 'Mine',
          createdAt: DateTime.utc(2026)),
      storage: storage,
    );
    expect((await fromApp.load())?.cookie, '_otwarchive_session=old');

    // Another profile does not see the first profile's session.
    final SecureSessionStore other = SecureSessionStore(
      storage: storage,
      namespace: sessionNamespaceFor('second-library'),
    );
    expect(await other.load(), isNull);
  });

  test('a saved session comes back with its user name and dates', () async {
    final DateTime savedAt = DateTime.utc(2026, 12, 1, 10, 30);
    await store.save(Ao3Session(
      cookie: '_otwarchive_session=abc123',
      username: 'reader',
      savedAt: savedAt,
      lastCheckedAt: DateTime.utc(2026, 12, 2, 9),
    ));

    final Ao3Session? loaded = await store.load();

    expect(loaded, isNotNull);
    expect(loaded!.cookie, '_otwarchive_session=abc123');
    expect(loaded.username, 'reader');
    expect(loaded.savedAt?.toUtc(), savedAt);
    expect(loaded.lastCheckedAt?.toUtc(), DateTime.utc(2026, 12, 2, 9));
    expect(loaded.isSignedIn, isTrue);
  });

  test('Sign Out deletes every saved key', () async {
    await store.save(const Ao3Session(cookie: '_otwarchive_session=abc123'));
    expect(storage.values, isNotEmpty);

    await store.clear();

    expect(storage.values, isEmpty);
    expect(await store.load(), isNull);
  });

  test('no saved session gives null', () async {
    expect(await store.load(), isNull);
  });

  test('unreadable storage gives null instead of a crash', () async {
    await store.save(const Ao3Session(cookie: '_otwarchive_session=abc123'));
    storage.throwOnRead = true;

    expect(await store.load(), isNull);
  });

  test('an empty cookie is never loaded as a signed-in session', () async {
    storage.values['ao3.session.cookie'] = '   ';
    expect(await store.load(), isNull);
  });

  test('the stored keys never mention a password', () async {
    await store.save(const Ao3Session(cookie: '_otwarchive_session=abc123'));
    for (final String key in storage.values.keys) {
      expect(key.toLowerCase().contains('password'), isFalse);
    }
  });

  test('saving an empty session is refused', () async {
    expect(
      () => store.save(const Ao3Session(cookie: '')),
      throwsArgumentError,
    );
  });
}
