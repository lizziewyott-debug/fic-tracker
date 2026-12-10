/// The saved AO3 session.
///
/// Only the AO3 cookie string is kept, never the password. It is stored with
/// Windows DPAPI or Android Keystore, so another person on the device cannot
/// read it. The session never goes into the library, a backup or a log.
library;

class Ao3Session {
  const Ao3Session({
    required this.cookie,
    this.username,
    this.savedAt,
    this.lastCheckedAt,
  });

  /// The Cookie header AO3 accepts, for example "_otwarchive_session=...".
  final String cookie;

  /// My AO3 user name, shown in Settings.
  final String? username;

  final DateTime? savedAt;

  /// The last time AO3 accepted the session.
  final DateTime? lastCheckedAt;

  bool get isSignedIn => cookie.trim().isNotEmpty;

  Ao3Session copyWith({
    String? cookie,
    String? username,
    DateTime? savedAt,
    DateTime? lastCheckedAt,
  }) {
    return Ao3Session(
      cookie: cookie ?? this.cookie,
      username: username ?? this.username,
      savedAt: savedAt ?? this.savedAt,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }
}

/// Saves the session in encrypted storage.
abstract class SessionStore {
  /// The saved session, or null when there is none.
  Future<Ao3Session?> load();

  Future<void> save(Ao3Session session);

  /// Signs out: the saved session is deleted.
  Future<void> clear();
}
