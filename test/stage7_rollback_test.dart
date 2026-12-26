/// Stage 7: rollback records, the backup before an update and the Windows
/// rollback steps with a fake installer. No real installer starts here.
library;

import 'dart:convert';
import 'dart:io';

import 'package:fic_tracker/core/backup/backup_service.dart';
import 'package:fic_tracker/core/errors/plain_problem.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:fic_tracker/core/updates/rollback.dart';
import 'package:fic_tracker/core/updates/update_controller.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

class _FakeRelease extends AppRelease {
  _FakeRelease({
    required super.version,
    required this.file,
  }) : super(notes: '', pageUrl: 'https://example.invalid/release');

  final ReleaseFile file;

  @override
  ReleaseFile? get fileForThisDevice => file;
}

class _FakeService extends UpdateService {
  _FakeService({
    required super.currentVersion,
    this.release,
    this.olderRelease,
  }) : super(
            client:
                MockClient((http.Request _) async => http.Response('', 404)));

  _FakeRelease? release;
  String downloadedText = 'installer';
  AppRelease? olderRelease;
  int downloadCalls = 0;
  int installerCalls = 0;
  File? installerFile;

  @override
  Future<AppRelease?> checkForUpdate({bool includeBeta = false}) async =>
      release;

  @override
  Future<AppRelease?> releaseForVersion(String version) async => olderRelease;

  @override
  Future<File> download(ReleaseFile file,
      {required Directory folder, void Function(int, int)? onProgress}) async {
    downloadCalls++;
    await folder.create(recursive: true);
    final File target = File(p.join(folder.path, file.name));
    await target.writeAsString(downloadedText);
    return target;
  }

  @override
  Future<void> startInstaller(File file) async {
    installerCalls++;
    installerFile = file;
  }
}

ReleaseFile _file(String name) => ReleaseFile(
      name: name,
      url: Uri.parse('https://example.invalid/$name'),
      sizeBytes: 9,
    );

void main() {
  test('the last install record survives a restart', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final RollbackStore store = RollbackStore(library.settings);
    expect(await store.lastInstall(), isNull);

    final InstallRecord written = InstallRecord(
      fromVersion: '1.4.0',
      toVersion: '1.5.0',
      backupPath: p.join(library.directory.path, 'backup.ficbackup'),
      at: DateTime.utc(2026, 12, 26, 10, 30),
    );
    await store.saveLastInstall(written);
    final InstallRecord? read = await store.lastInstall();
    expect(read, isNotNull);
    expect(read!.fromVersion, '1.4.0');
    expect(read.toVersion, '1.5.0');
    expect(read.backupPath, written.backupPath);
    expect(read.at.toUtc(), written.at);
  });

  test('rollback only matches the running version and an existing backup',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final String backup =
        p.join(library.directory.path, 'before-update.ficbackup');
    await File(backup).writeAsString('placeholder');
    await RollbackStore(library.settings).saveLastInstall(InstallRecord(
      fromVersion: '1.4.0',
      toVersion: '1.5.0+17',
      backupPath: backup,
      at: DateTime.now(),
    ));

    expect(
        await rollbackForCurrentVersion(library.settings, '1.5.0'), isNotNull,
        reason: 'the build number after + is ignored');
    expect(await rollbackForCurrentVersion(library.settings, '1.6.0'), isNull);

    await File(backup).delete();
    expect(await rollbackForCurrentVersion(library.settings, '1.5.0'), isNull,
        reason: 'a missing backup cannot be restored');
  });

  test('an older release can be found even when this copy is newer', () async {
    final UpdateService service = UpdateService(
      currentVersion: '1.5.0',
      client: MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<Object?>[
            <String, Object?>{
              'tag_name': 'v1.5.0',
              'body': '',
              'html_url': 'https://example.invalid/1.5.0',
              'assets': <Object?>[],
            },
            <String, Object?>{
              'tag_name': 'v1.4.0',
              'body': '',
              'html_url': 'https://example.invalid/1.4.0',
              'assets': <Object?>[
                <String, Object?>{
                  'name': 'fic-tracker-1.4.0-setup.exe',
                  'browser_download_url': 'https://example.invalid/setup.exe',
                  'size': 12,
                  'digest': null,
                },
              ],
            },
          ]),
          200,
        );
      }),
    );

    expect(await service.checkForUpdate(includeBeta: true), isNull);
    final AppRelease? old = await service.releaseForVersion('1.4.0');
    expect(old, isNotNull);
    expect(old!.version, '1.4.0');
    expect(old.windows?.name, 'fic-tracker-1.4.0-setup.exe');
    expect(await service.releaseForVersion('1.3.0'), isNull);
  });

  test('an update makes a backup first and records it before installing',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final Directory folder =
        Directory(p.join(library.directory.path, 'updates'));
    final _FakeRelease release = _FakeRelease(
      version: '1.5.0',
      file: _file('fic-tracker-1.5.0.apk'),
    );
    final _FakeService service =
        _FakeService(currentVersion: '1.4.0', release: release);
    final String backupPath =
        p.join(library.directory.path, 'before-update.ficbackup');
    await File(backupPath).writeAsString('backup placeholder');
    int backupCalls = 0;
    final UpdateController updates = UpdateController(
      service: service,
      settings: library.settings,
      folder: folder,
      exitForInstall: () {},
      backupBeforeUpdate: () async {
        backupCalls++;
        return backupPath;
      },
    );
    addTearDown(updates.dispose);
    await updates.load();
    await updates.check();

    final bool started = await updates.installNow();

    expect(started, isTrue);
    expect(backupCalls, 1);
    expect(service.downloadCalls, 1);
    expect(service.installerCalls, 1);
    expect(updates.failed, isFalse);
    final InstallRecord? record =
        await RollbackStore(library.settings).lastInstall();
    expect(record, isNotNull);
    expect(record!.fromVersion, '1.4.0');
    expect(record.toVersion, '1.5.0');
    expect(record.backupPath, backupPath);
  });

  test('a failed backup stops the update before any installer starts',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final Directory folder =
        Directory(p.join(library.directory.path, 'updates'));
    final _FakeRelease release = _FakeRelease(
      version: '1.5.0',
      file: _file('fic-tracker-1.5.0.apk'),
    );
    final _FakeService service =
        _FakeService(currentVersion: '1.4.0', release: release);
    final UpdateController updates = UpdateController(
      service: service,
      settings: library.settings,
      folder: folder,
      exitForInstall: () {},
      backupBeforeUpdate: () async {
        throw const BackupException('The backup did not pass its check.');
      },
    );
    addTearDown(updates.dispose);
    await updates.load();
    await updates.check();

    final bool started = await updates.installNow();

    expect(started, isFalse);
    expect(service.installerCalls, 0);
    expect(updates.failed, isTrue);
    expect(updates.message, isNotNull);
    final PlainProblem problem = describeProblem(
        const BackupException('The backup did not pass its check.'));
    expect(problem.whatIsSafe, contains('safe'));
    expect(await RollbackStore(library.settings).lastInstall(), isNull);
  });

  test('rolling back restores the pre-update backup and keeps a safety copy',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    await library.workDao.insertMany(SampleData.generate(4, randomSeed: 9));
    final BackupService backups = BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      appVersion: '1.4.0',
    );
    final BackupInfo before =
        await backups.createBackup(note: 'Before the update');
    expect(before.workCount, 4);

    // The newer version adds one fic after the update.
    await library.workDao.insert(const Work(
      ao3Id: 'after-update',
      title: 'Added After The Update',
    ));
    expect(await library.workDao.totalCount(), 5);
    await RollbackStore(library.settings).saveLastInstall(InstallRecord(
      fromVersion: '1.4.0',
      toVersion: '1.5.0',
      backupPath: before.path,
      at: DateTime.now(),
    ));

    final _FakeService service = _FakeService(
      currentVersion: '1.5.0',
      olderRelease: AppRelease(
        version: '1.4.0',
        notes: '',
        pageUrl: 'https://example.invalid/1.4.0',
        windows: _file('fic-tracker-1.4.0-setup.exe'),
      ),
    );
    final List<String> started = <String>[];
    final RollbackResult result = await RollbackService(
      backups: backups,
      settings: library.settings,
      updates: service,
      downloadFolder: Directory(p.join(library.directory.path, 'updates')),
      canInstallHere: true,
      startInstaller: (File file) async => started.add(file.path),
    ).rollBack();

    expect(result.previousVersion, '1.4.0');
    expect(result.startedInstaller, isTrue);
    expect(started, hasLength(1));
    expect(started.single, endsWith('fic-tracker-1.4.0-setup.exe'));
    expect(await library.workDao.totalCount(), 4,
        reason: 'the library is back to the backup made before the update');
    expect(File(result.safetyBackupPath).existsSync(), isTrue);
    expect((await backups.verify(result.safetyBackupPath)).workCount, 5,
        reason: 'the library from before the rollback was saved too');
    expect(service.downloadCalls, 1);
  });

  test('rollback on this device without in-app install gives a plain reason',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final BackupInfo before = await BackupService(
      database: library.database,
      settings: library.settings,
      defaultFolder: Directory(p.join(library.directory.path, 'backups')),
    ).createBackup();
    await RollbackStore(library.settings).saveLastInstall(InstallRecord(
      fromVersion: '1.4.0',
      toVersion: '1.5.0',
      backupPath: before.path,
      at: DateTime.now(),
    ));
    final RollbackService rollback = RollbackService(
      backups: BackupService(
        database: library.database,
        settings: library.settings,
        defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      ),
      settings: library.settings,
      updates: _FakeService(currentVersion: '1.5.0'),
      downloadFolder: Directory(p.join(library.directory.path, 'updates')),
      canInstallHere: false,
    );

    await expectLater(
      rollback.rollBack,
      throwsA(isA<RollbackException>().having(
          (RollbackException e) => e.message, 'message', contains('Windows'))),
    );
  });

  test('rollback with no recorded update points to the earlier release steps',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final RollbackService rollback = RollbackService(
      backups: BackupService(
        database: library.database,
        settings: library.settings,
        defaultFolder: Directory(p.join(library.directory.path, 'backups')),
      ),
      settings: library.settings,
      updates: _FakeService(currentVersion: '1.5.0'),
      downloadFolder: Directory(p.join(library.directory.path, 'updates')),
    );

    await expectLater(
      rollback.rollBack,
      throwsA(isA<RollbackException>().having(
          (RollbackException e) => e.message, 'message', contains('nothing'))),
    );
  });
}
