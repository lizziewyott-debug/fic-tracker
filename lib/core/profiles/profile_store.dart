/// More than one library: a profile for each AO3 account, or a private one.
///
/// Every profile has its own folder, and inside it its own library file,
/// settings, backups, downloads and sync files. The first profile keeps the
/// files the app already had in its main folder, so an older version needs no
/// move and nothing is lost.
///
/// The list of profiles lives in one small JSON file. A profile can have a PIN;
/// the PIN itself is never written down, only a salted hash of it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// One profile: a name, a folder, and an optional PIN.
class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.createdAt,
    this.pinHash,
    this.pinSalt,
    this.pinRounds = ProfileStore.pinRounds,
  });

  /// The folder name. It never changes, so a rename moves no file.
  final String id;

  /// The name I see.
  final String name;

  final DateTime createdAt;

  /// The salted hash of the PIN, in hex. Null when there is no PIN.
  final String? pinHash;
  final String? pinSalt;
  final int pinRounds;

  bool get isLocked => pinHash != null && pinSalt != null;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (pinHash != null) 'pinHash': pinHash,
        if (pinSalt != null) 'pinSalt': pinSalt,
        'pinRounds': pinRounds,
      };

  static Profile? fromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final String id = (value['id'] as String?)?.trim() ?? '';
    final String name = (value['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty || !ProfileStore.isSafeId(id)) {
      return null;
    }
    final DateTime createdAt =
        DateTime.tryParse(value['createdAt']?.toString() ?? '')?.toLocal() ??
            DateTime.now();
    final String? hash = value['pinHash']?.toString();
    final String? salt = value['pinSalt']?.toString();
    final int rounds =
        (value['pinRounds'] as num?)?.toInt() ?? ProfileStore.pinRounds;
    return Profile(
      id: id,
      name: name,
      createdAt: createdAt,
      pinHash: hash == null || hash.isEmpty ? null : hash,
      pinSalt: salt == null || salt.isEmpty ? null : salt,
      pinRounds: rounds < 1000 ? ProfileStore.pinRounds : rounds,
    );
  }

  Profile copyWith({
    String? name,
    String? pinHash,
    String? pinSalt,
    int? pinRounds,
  }) {
    return Profile(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      pinHash: pinHash ?? this.pinHash,
      pinSalt: pinSalt ?? this.pinSalt,
      pinRounds: pinRounds ?? this.pinRounds,
    );
  }

  /// The same profile with no PIN.
  Profile unlocked() => Profile(id: id, name: name, createdAt: createdAt);
}

/// The list of profiles and where each one keeps its files.
class ProfileStore {
  ProfileStore({required this.rootFolder, this.fileName = 'profiles.json'});

  /// How many times a PIN is hashed. High enough to slow a guess down, low
  /// enough that unlocking is instant.
  static const int pinRounds = 20000;

  /// The first profile keeps the files the app always used.
  static const String firstId = 'default';

  final String rootFolder;
  final String fileName;

  String get filePath => p.join(rootFolder, fileName);

  /// A profile id is a folder name: letters, digits, a dash. Nothing else.
  static bool isSafeId(String id) =>
      id.isNotEmpty && RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(id);

  /// The folder of one profile. The first one is the app's own folder.
  String folderFor(String id) =>
      id == firstId ? rootFolder : p.join(rootFolder, 'profiles', id);

  String libraryPath(String id) => p.join(folderFor(id), 'fic_tracker.sqlite');

  String backupsFolder(String id) => p.join(folderFor(id), 'backups');

  /// Every profile, the first one first.
  Future<List<Profile>> list() async {
    final List<Profile> found = await _read();
    if (found.isNotEmpty) {
      return found;
    }
    final Profile first = Profile(
      id: firstId,
      name: 'Main',
      createdAt: DateTime.now(),
    );
    await _write(<Profile>[first], firstId);
    return <Profile>[first];
  }

  /// The profile the app opens. A saved id that is no longer there goes back
  /// to the first profile.
  Future<Profile> current() async {
    final List<Profile> all = await list();
    final String id = await _currentId();
    for (final Profile profile in all) {
      if (profile.id == id) {
        return profile;
      }
    }
    await _write(all, all.first.id);
    return all.first;
  }

  Future<Profile?> byId(String id) async {
    for (final Profile profile in await list()) {
      if (profile.id == id) {
        return profile;
      }
    }
    return null;
  }

  /// Makes a profile with its own empty folder. The library file appears when
  /// the app opens that profile.
  Future<Profile> create(String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      throw const FormatException('A profile needs a name.');
    }
    final List<Profile> all = await list();
    final String id = _freeId(clean, all);
    final Profile profile = Profile(
      id: id,
      name: clean,
      createdAt: DateTime.now(),
    );
    await Directory(folderFor(id)).create(recursive: true);
    await _write(<Profile>[...all, profile], await _currentId());
    return profile;
  }

  Future<void> rename(String id, String name) async {
    final String clean = name.trim();
    if (clean.isEmpty) {
      return;
    }
    final List<Profile> all = await list();
    final List<Profile> next = <Profile>[
      for (final Profile profile in all)
        profile.id == id ? profile.copyWith(name: clean) : profile,
    ];
    await _write(next, await _currentId());
  }

  /// Takes a profile away from the list. Its folder is moved aside, never
  /// deleted, so nothing that was written can be lost by mistake.
  Future<void> remove(String id) async {
    final List<Profile> all = await list();
    if (all.length <= 1 || all.first.id == id) {
      return;
    }
    final List<Profile> next =
        all.where((Profile profile) => profile.id != id).toList();
    final Directory folder = Directory(folderFor(id));
    if (await folder.exists()) {
      final String stamp = DateTime.now().millisecondsSinceEpoch.toString();
      await folder.rename(p.join(rootFolder, 'profiles', 'removed-$id-$stamp'));
    }
    final String currentId = await _currentId();
    await _write(
      next,
      currentId == id ? next.first.id : currentId,
    );
  }

  Future<void> switchTo(String id) async {
    final List<Profile> all = await list();
    final bool known = all.any((Profile profile) => profile.id == id);
    if (!known) {
      return;
    }
    await _write(all, id);
  }

  /// Sets a PIN, or clears it with null or an empty string.
  Future<void> setPin(String id, String? pin) async {
    final String clean = pin?.trim() ?? '';
    final List<Profile> all = await list();
    if (clean.isEmpty) {
      await _write(<Profile>[
        for (final Profile profile in all)
          profile.id == id ? profile.unlocked() : profile,
      ], await _currentId());
      return;
    }
    final String salt = _newSalt();
    final String hash = hashPin(clean, salt, pinRounds);
    await _write(<Profile>[
      for (final Profile profile in all)
        profile.id == id
            ? profile.copyWith(
                pinHash: hash, pinSalt: salt, pinRounds: pinRounds)
            : profile,
    ], await _currentId());
  }

  /// True when the PIN is the one saved for this profile.
  Future<bool> checkPin(String id, String pin) async {
    final Profile? profile = await byId(id);
    if (profile == null || !profile.isLocked) {
      return true;
    }
    final String hash =
        hashPin(pin.trim(), profile.pinSalt!, profile.pinRounds);
    return hash == profile.pinHash;
  }

  Future<String> _currentId() async {
    final File file = File(filePath);
    if (!await file.exists()) {
      return firstId;
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        final String id = decoded['current']?.toString() ?? firstId;
        return isSafeId(id) ? id : firstId;
      }
    } on Object {
      // A file that cannot be read only means the first profile is used.
    }
    return firstId;
  }

  Future<List<Profile>> _read() async {
    final File file = File(filePath);
    if (!await file.exists()) {
      return <Profile>[];
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) {
        return <Profile>[];
      }
      final Object? raw = decoded['profiles'];
      if (raw is! List) {
        return <Profile>[];
      }
      final List<Profile> out = <Profile>[
        for (final Object? item in raw)
          if (Profile.fromJson(item) != null) Profile.fromJson(item)!,
      ];
      // The first profile must be in the list, because the app's own folder
      // belongs to it.
      if (!out.any((Profile profile) => profile.id == firstId)) {
        out.insert(
          0,
          Profile(id: firstId, name: 'Main', createdAt: DateTime.now()),
        );
      }
      return out;
    } on Object {
      return <Profile>[];
    }
  }

  Future<void> _write(List<Profile> profiles, String currentId) async {
    await Directory(rootFolder).create(recursive: true);
    final String text = const JsonEncoder.withIndent('  ').convert(
      <String, Object?>{
        'version': 1,
        'current': currentId,
        'profiles': <Map<String, Object?>>[
          for (final Profile profile in profiles) profile.toJson(),
        ],
      },
    );
    final File temp = File('$filePath.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(filePath);
  }

  String _freeId(String name, List<Profile> existing) {
    final String base = name
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    String candidate = base.isEmpty ? 'profile' : base;
    if (candidate.length > 32) {
      candidate = candidate.substring(0, 32);
    }
    if (candidate == firstId) {
      candidate = 'profile-$firstId';
    }
    final Set<String> taken = <String>{
      for (final Profile profile in existing) profile.id,
    };
    if (!taken.contains(candidate)) {
      return candidate;
    }
    for (int i = 2; i < 1000; i++) {
      final String next = '$candidate-$i';
      if (!taken.contains(next)) {
        return next;
      }
    }
    return '$candidate-${DateTime.now().millisecondsSinceEpoch}';
  }

  /// A fresh random salt, so the same PIN on two profiles never makes the
  /// same hash.
  /// A new random salt for one PIN. Sixteen bytes, in hex.
  String _newSalt() {
    final Random random = Random.secure();
    final List<int> bytes = <int>[
      for (int i = 0; i < 16; i++) random.nextInt(256),
    ];
    return bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// The stored hash: the salt and the PIN hashed many times.
String hashPin(String pin, String salt, int rounds) {
  List<int> bytes = utf8.encode('$salt:$pin');
  for (int i = 0; i < rounds; i++) {
    bytes = sha256.convert(bytes).bytes;
  }
  return bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
}
