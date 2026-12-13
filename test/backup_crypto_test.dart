/// Password protection for backups: lock, open, refuse a wrong password or a
/// changed file, and keep the password out of the file.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fic_tracker/core/backup/backup_crypto.dart';
import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  test('a locked file opens only with its own password', () async {
    final Uint8List secret = Uint8List.fromList(utf8.encode('my library'));
    final Uint8List locked = await encryptFile(
      bytes: secret,
      password: 'a long enough password',
      rounds: kFastPasswordRounds,
      appVersion: '1.2.0-test',
    );

    expect(looksEncrypted(locked), isTrue);
    expect(utf8.decode(locked, allowMalformed: true).contains('my library'),
        isFalse,
        reason: 'the file must not hold the words in the clear');

    final EncryptedFileHeader header = readEncryptedHeader(locked);
    expect(header.rounds, kFastPasswordRounds);
    expect(header.appVersion, '1.2.0-test');
    expect(header.salt.length, 16);
    expect(header.nonce.length, 12);

    final Uint8List opened =
        await decryptFile(bytes: locked, password: 'a long enough password');
    expect(opened, secret);

    await expectLater(
      decryptFile(bytes: locked, password: 'the wrong password'),
      throwsA(isA<BackupPasswordWrong>()),
    );
  });

  test('a changed locked file is refused', () async {
    final Uint8List locked = await encryptFile(
      bytes: <int>[1, 2, 3, 4, 5, 6],
      password: 'another long password',
      rounds: kFastPasswordRounds,
    );
    final Uint8List changed = Uint8List.fromList(locked);
    changed[changed.length - 20] ^= 0x01;

    await expectLater(
      decryptFile(bytes: changed, password: 'another long password'),
      throwsA(isA<BackupPasswordWrong>()),
    );
  });

  test('a password strength hint uses length and mixed characters', () {
    expect(passwordStrength(''), PasswordStrength.weak);
    expect(passwordStrength('short'), PasswordStrength.weak);
    expect(passwordStrength('simplepassword'), PasswordStrength.fair);
    expect(
        passwordStrength('Long enough password 42!'), PasswordStrength.strong);
  });

  test('an encrypted backup is checked, previewed and restored', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(4, randomSeed: 12));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      appVersion: '1.2.0-test',
    );
    const String password = 'a good long password';
    final BackupInfo info =
        await backups.createBackup(password: password, note: 'locked');

    expect(info.isVerified, isTrue, reason: info.note ?? '');
    expect(info.isEncrypted, isTrue);
    expect(info.appVersion, '1.2.0-test');
    expect(info.workCount, 4);
    expect(looksEncrypted(await File(info.path).readAsBytes()), isTrue);

    final BackupInfo noPassword = await backups.verify(info.path);
    expect(noPassword.isVerified, isFalse);
    expect(noPassword.note, contains('password'));

    final BackupInfo wrong = await backups.verify(info.path, password: 'nope');
    expect(wrong.isVerified, isFalse);

    final BackupPreview lockedPreview = await backups.preview(info.path);
    expect(lockedPreview.isEncrypted, isTrue);
    expect(lockedPreview.canRestore, isFalse);

    final BackupPreview preview =
        await backups.preview(info.path, password: password);
    expect(preview.canRestore, isTrue, reason: preview.problem ?? '');
    expect(preview.workCount, 4);
    expect(preview.appVersion, '1.2.0-test');
    expect(preview.schemaVersion, greaterThan(0));

    await library.workDao
        .insertMany(SampleData.generate(9, randomSeed: 12).sublist(4));
    expect(await library.workDao.totalCount(), 9);

    await expectLater(
      backups.restore(info.path),
      throwsA(isA<BackupException>()),
    );
    expect(await library.workDao.totalCount(), 9,
        reason: 'a locked backup is not restored without its password');

    await backups.restore(info.path, password: password);
    expect(await library.workDao.totalCount(), 4);
  });

  test('the password is not written into the backup file', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(2, randomSeed: 3));

    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    );
    const String password = 'never-write-this-down';
    final BackupInfo info = await backups.createBackup(password: password);
    final String bytes =
        latin1.decode(await File(info.path).readAsBytes(), allowInvalid: true);
    expect(bytes.contains(password), isFalse);
    expect(bytes.contains('never-write'), isFalse);
  });
}
