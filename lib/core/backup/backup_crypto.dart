/// Optional password protection for backup files and .ficsync files.
///
/// One format serves both, so a locked file is read the same way everywhere:
///
///     FICTRACKER-ENC1\n
///     <4 bytes: header length, big endian>
///     <header JSON: version, kdf, rounds, salt, nonce, made at, app version>
///     <the file itself, encrypted>
///     <16 byte AES-GCM tag>
///
/// The key comes from the password with PBKDF2-HMAC-SHA256, and the file is
/// sealed with AES-256-GCM. A wrong password, or a changed file, fails the
/// check and nothing is written. The password is never stored: it lives in
/// memory for one save or one read.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// The first line of an encrypted file. It lets the app ask for a password
/// before it tries to read the file.
const String kEncryptedMagic = 'FICTRACKER-ENC1\n';

/// The usual number of key rounds. Slow enough to make guessing expensive,
/// quick enough on a phone.
const int kDefaultPasswordRounds = 210000;

/// Rounds a test uses, so a test stays fast. A real file always writes its own
/// number into the header, so an old file keeps opening.
const int kFastPasswordRounds = 1000;

/// The header of an encrypted file, before the password is known.
class EncryptedFileHeader {
  const EncryptedFileHeader({
    required this.rounds,
    required this.salt,
    required this.nonce,
    required this.createdAt,
    required this.appVersion,
  });

  final int rounds;
  final Uint8List salt;
  final Uint8List nonce;
  final DateTime? createdAt;
  final String appVersion;

  /// The words for the password prompt.
  String get description {
    final String when = createdAt == null
        ? 'An encrypted Fic Tracker file'
        : 'An encrypted Fic Tracker file from '
            '${createdAt!.toLocal().toIso8601String().substring(0, 10)}';
    return when;
  }
}

/// A file is locked and needs a password.
class BackupPasswordRequired implements Exception {
  const BackupPasswordRequired(this.fileName);

  final String fileName;

  @override
  String toString() =>
      'This file is password protected. Type the password to open it.';
}

/// The password did not open the file, or the file changed after it was saved.
class BackupPasswordWrong implements Exception {
  const BackupPasswordWrong();

  @override
  String toString() =>
      'That password did not open this file. Check the password and try '
      'again. Nothing was changed.';
}

/// True when [bytes] start with the mark of an encrypted file.
bool looksEncrypted(List<int> bytes) {
  if (bytes.length < kEncryptedMagic.length + 8) {
    return false;
  }
  final List<int> mark = utf8.encode(kEncryptedMagic);
  for (int i = 0; i < mark.length; i++) {
    if (bytes[i] != mark[i]) {
      return false;
    }
  }
  return true;
}

/// Reads the header of an encrypted file. Throws when the file is damaged.
EncryptedFileHeader readEncryptedHeader(Uint8List bytes) {
  final int start = utf8.encode(kEncryptedMagic).length;
  if (bytes.length < start + 4) {
    throw const FormatException('The encrypted file is too short.');
  }
  final ByteData view = ByteData.sublistView(bytes);
  final int headerLength = view.getUint32(start);
  if (headerLength <= 0 || start + 4 + headerLength > bytes.length) {
    throw const FormatException('The encrypted file header is damaged.');
  }
  final Object? decoded = jsonDecode(
    utf8.decode(bytes.sublist(start + 4, start + 4 + headerLength)),
  );
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('The encrypted file header is damaged.');
  }
  final String salt = '${decoded['salt'] ?? ''}';
  final String nonce = '${decoded['nonce'] ?? ''}';
  if (salt.isEmpty || nonce.isEmpty) {
    throw const FormatException('The encrypted file header is damaged.');
  }
  return EncryptedFileHeader(
    rounds: (decoded['rounds'] as num?)?.toInt() ?? kDefaultPasswordRounds,
    salt: base64Decode(salt),
    nonce: base64Decode(nonce),
    createdAt: DateTime.tryParse('${decoded['createdAt'] ?? ''}'),
    appVersion: '${decoded['appVersion'] ?? ''}',
  );
}

/// Locks [bytes] with [password]. The result is one file that holds its own
/// header, so it opens on any device with the password.
Future<Uint8List> encryptFile({
  required List<int> bytes,
  required String password,
  String appVersion = '',
  int rounds = kDefaultPasswordRounds,
  DateTime? createdAt,
}) async {
  final int useRounds =
      rounds < kFastPasswordRounds ? kFastPasswordRounds : rounds;
  final Random random = Random.secure();
  final Uint8List salt = _randomBytes(random, 16);
  final Uint8List nonce = _randomBytes(random, 12);
  final SecretKey key = await _deriveKey(password, salt, useRounds);
  final SecretBox box =
      await AesGcm.with256bits().encrypt(bytes, secretKey: key, nonce: nonce);

  final DateTime when = (createdAt ?? DateTime.now()).toUtc();
  final Map<String, Object?> header = <String, Object?>{
    'version': 1,
    'kdf': 'pbkdf2-hmac-sha256',
    'cipher': 'aes-256-gcm',
    'rounds': useRounds,
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'createdAt': when.toIso8601String(),
    'appVersion': appVersion,
  };
  final Uint8List headerBytes =
      Uint8List.fromList(utf8.encode(jsonEncode(header)));
  final Uint8List mark = Uint8List.fromList(utf8.encode(kEncryptedMagic));
  final ByteData length = ByteData(4)..setUint32(0, headerBytes.length);

  final BytesBuilder out = BytesBuilder(copy: false);
  out.add(mark);
  out.add(length.buffer.asUint8List());
  out.add(headerBytes);
  out.add(box.cipherText);
  out.add(box.mac.bytes);
  return out.toBytes();
}

/// Opens an encrypted file. Throws [BackupPasswordWrong] when the password is
/// wrong or the file changed.
Future<Uint8List> decryptFile({
  required List<int> bytes,
  required String password,
}) async {
  final Uint8List all = Uint8List.fromList(bytes);
  final EncryptedFileHeader header = readEncryptedHeader(all);
  final Uint8List mark = Uint8List.fromList(utf8.encode(kEncryptedMagic));
  final ByteData view = ByteData.sublistView(all);
  final int headerLength = view.getUint32(mark.length);
  final int bodyStart = mark.length + 4 + headerLength;
  if (all.length < bodyStart + 16) {
    throw const BackupPasswordWrong();
  }
  final Uint8List cipherText = all.sublist(bodyStart, all.length - 16);
  final Uint8List mac = all.sublist(all.length - 16);
  final SecretKey key = await _deriveKey(password, header.salt, header.rounds);
  try {
    final List<int> clear = await AesGcm.with256bits().decrypt(
      SecretBox(cipherText, nonce: header.nonce, mac: Mac(mac)),
      secretKey: key,
    );
    return Uint8List.fromList(clear);
  } on SecretBoxAuthenticationError {
    throw const BackupPasswordWrong();
  } on Object {
    throw const BackupPasswordWrong();
  }
}

Future<SecretKey> _deriveKey(
  String password,
  List<int> salt,
  int rounds,
) {
  return Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: rounds,
    bits: 256,
  ).deriveKey(
    secretKey: SecretKey(utf8.encode(password)),
    nonce: salt,
  );
}

Uint8List _randomBytes(Random random, int count) => Uint8List.fromList(
      <int>[for (int i = 0; i < count; i++) random.nextInt(256)],
    );

/// How strong a password looks. It is a hint, not a rule: every password is
/// accepted, because a lost password cannot be recovered.
enum PasswordStrength { weak, fair, strong }

PasswordStrength passwordStrength(String password) {
  if (password.length < 8) {
    return PasswordStrength.weak;
  }
  int kinds = 0;
  if (RegExp('[a-z]').hasMatch(password)) {
    kinds++;
  }
  if (RegExp('[A-Z]').hasMatch(password)) {
    kinds++;
  }
  if (RegExp('[0-9]').hasMatch(password)) {
    kinds++;
  }
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) {
    kinds++;
  }
  if (password.length >= 16 || (password.length >= 12 && kinds >= 3)) {
    return PasswordStrength.strong;
  }
  if (password.length >= 12 || (password.length >= 8 && kinds >= 2)) {
    return PasswordStrength.fair;
  }
  return PasswordStrength.weak;
}
