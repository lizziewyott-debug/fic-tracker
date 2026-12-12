/// Release 1.1.0: the version, the safe upgrade from 1.0.0, and the update.
///
/// The library a 1.0.0 app wrote is made here with the same schema, then
/// opened the way 1.1.0 opens it. Every fic, note, tag, flag, downloaded file,
/// profile and PIN is checked afterwards. No real library and no real AO3 page
/// is used.
library;

import 'dart:io';

import 'package:fic_tracker/core/db/app_database.dart';
import 'package:fic_tracker/core/db/dao/work_dao.dart';
import 'package:fic_tracker/core/db/schema.dart';
import 'package:fic_tracker/core/ficsync/sync_file.dart';
import 'package:fic_tracker/core/models/author.dart';
import 'package:fic_tracker/core/models/enums.dart';
import 'package:fic_tracker/core/models/tag.dart';
import 'package:fic_tracker/core/models/work.dart';
import 'package:fic_tracker/core/profiles/profile_store.dart';
import 'package:fic_tracker/core/updates/update_service.dart';
import 'package:fic_tracker/main.dart' show kAppVersion;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory home;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('fic_release_110_');
  });

  tearDown(() async {
    if (home.existsSync()) {
      await home.delete(recursive: true);
    }
  });

  /// The library file as the 1.0.0 app left it. Version 1.0.0 shipped schema
  /// version 10, so this file is the real shape of a 1.0.0 library.
  Future<String> writeVersion100Library({String? filePath}) async {
    expect(kSchemaVersion, 10,
        reason: 'a 1.0.0 library was written with schema version 10');
    final String path = p.join(home.path, 'fic_tracker.sqlite');
    final AppDatabase old = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
    );
    await old.open();
    final WorkDao dao = WorkDao.fromAppDatabase(old);
    await dao.insert(Work(
      ao3Id: '100-1',
      title: 'The lighthouse at the end of the road',
      summary: 'A made-up summary.',
      wordCount: 4200,
      chaptersPosted: 1,
      chaptersTotal: 1,
      readingStatus: ReadingStatus.reading,
      isFavorite: true,
      notes: 'My own note about this one.',
      filePath: filePath,
      tags: const <Tag>[
        Tag(name: 'Fluff', kind: TagKind.freeform, position: 0),
      ],
      authors: const <Author>[Author(name: 'Made-up Author')],
    ));
    await dao.insert(const Work(
      ao3Id: '100-2',
      title: 'A work AO3 no longer shows',
      readingStatus: ReadingStatus.dropped,
      isDeletedOnAo3: true,
      notes: 'Gone from AO3, kept here.',
      isHidden: true,
      localOverrides: <String>{'notes'},
    ));
    await old.close();
    return path;
  }

  test('the app says it is 1.1.0', () {
    expect(kAppVersion, '1.1.0');
  });

  test('a 1.0.0 library keeps every fic, note, tag and flag', () async {
    final String path = await writeVersion100Library();

    // Open it the way 1.1.0 does, at start-up.
    final AppDatabase next = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
    );
    await next.open();
    addTearDown(next.close);

    expect(next.lastRestoreNote, isNull);
    final List<Work> works = await WorkDao.fromAppDatabase(next).all();
    expect(works.length, 2);

    final Work first = works.firstWhere((Work w) => w.ao3Id == '100-1');
    expect(first.title, 'The lighthouse at the end of the road');
    expect(first.notes, 'My own note about this one.');
    expect(first.isFavorite, isTrue);
    expect(first.readingStatus, ReadingStatus.reading);
    expect(first.wordCount, 4200);
    expect(first.tags.map((Tag tag) => tag.name), contains('Fluff'));
    expect(first.authors.map((Author author) => author.name),
        contains('Made-up Author'));

    final Work second = works.firstWhere((Work w) => w.ao3Id == '100-2');
    expect(second.isDeletedOnAo3, isTrue,
        reason: 'the deleted-work flag is kept');
    expect(second.readingStatus, ReadingStatus.dropped);
    expect(second.notes, 'Gone from AO3, kept here.');
    expect(second.isHidden, isTrue, reason: 'hiding a fic is kept');
    expect(second.localOverrides, contains('notes'),
        reason: 'a note I changed stays mine');
  });

  test('a downloaded file is still there and still linked', () async {
    final String folder = p.join(home.path, 'downloads', '100-1');
    await Directory(folder).create(recursive: true);
    final File story = File(p.join(folder, 'story.epub'));
    await story.writeAsString('a made-up story file');
    final String path = await writeVersion100Library(filePath: story.path);

    final AppDatabase later = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
    );
    await later.open();
    addTearDown(later.close);
    final Work after = (await WorkDao.fromAppDatabase(later).all())
        .firstWhere((Work w) => w.ao3Id == '100-1');

    expect(after.filePath, story.path);
    expect(File(after.filePath!).existsSync(), isTrue);
    expect(File(after.filePath!).readAsStringSync(), 'a made-up story file');
  });

  test('profiles and their PINs survive the update', () async {
    final ProfileStore store = ProfileStore(rootFolder: home.path);
    final Profile second = await store.create('Second library');
    await store.setPin(second.id, '4821');
    final Profile first = await store.current();

    final ProfileStore after = ProfileStore(rootFolder: home.path);
    final List<Profile> all = await after.list();

    expect(all.map((Profile profile) => profile.id),
        <String>[first.id, second.id]);
    expect((await after.byId(second.id))!.name, 'Second library');
    expect(await after.checkPin(second.id, '4821'), isTrue);
    expect(await after.checkPin(second.id, '0000'), isFalse);
  });

  test('a change that fails puts the earlier copy back', () async {
    final String path = p.join(home.path, 'old.sqlite');
    final AppDatabase old = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
      schemaVersion: 1,
      migrationSteps: const <MigrationStep>[],
    );
    await old.open();
    // A version 1 file has the original columns, so the row is written the
    // way the 1.0.0 app wrote it.
    await old.db.insert('works', <String, Object?>{
      'ao3_id': '100-9',
      'title': 'A fic that must come back',
      'notes': 'Keep me.',
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
    await old.close();

    final AppDatabase next = AppDatabase(
      filePath: path,
      factory: databaseFactoryFfi,
      schemaVersion: 2,
      migrationSteps: const <MigrationStep>[
        MigrationStep(2, <String>['THIS IS NOT SQL']),
      ],
    );

    await expectLater(next.open(), throwsA(isA<DatabaseMigrationFailure>()));
    expect(next.lastRestoreNote, isNotNull);
    expect(next.lastRestoreNote, contains('put back your earlier copy'));

    // The copy of the file is kept, and the data is still in the library.
    final Directory safety = Directory(p.join(home.path, 'migration-safety'));
    expect(safety.existsSync(), isTrue);
    expect(safety.listSync().whereType<File>().length, 1);
    final List<Map<String, Object?>> rows =
        await next.db.rawQuery('SELECT ao3_id, title, notes FROM works');
    expect(rows.single['title'], 'A fic that must come back');
    expect(rows.single['notes'], 'Keep me.');
    await next.close();
  });

  test('a 1.0.0 app is offered 1.1.0 with the same file names', () async {
    final UpdateService service = UpdateService(
      currentVersion: '1.0.0',
      client: _FakeClient(<String, Object?>{
        'tag_name': 'v1.1.0',
        'body': 'Fic Tracker 1.1.0 — make the app yours.',
        'html_url': 'https://example.invalid/releases/v1.1.0',
        'published_at': '2026-12-12T10:00:00Z',
        'assets': <Object?>[
          <String, Object?>{
            'name': 'FicTracker-Setup.exe',
            'browser_download_url':
                'https://example.invalid/FicTracker-Setup.exe',
            'size': 14000000,
            'digest': 'sha256:${'a' * 64}',
          },
          <String, Object?>{
            'name': 'FicTracker.apk',
            'browser_download_url': 'https://example.invalid/FicTracker.apk',
            'size': 70000000,
            'digest': 'sha256:${'b' * 64}',
          },
        ],
      }),
    );

    final AppRelease? release = await service.checkForUpdate();

    expect(release, isNotNull);
    expect(release!.version, '1.1.0');
    expect(release.windows?.name, 'FicTracker-Setup.exe');
    expect(release.android?.name, 'FicTracker.apk');
    expect(release.windows?.sha256, 'a' * 64);
    expect(release.android?.sha256, 'b' * 64);
  });

  test('the language travels, and a 1.0.0 sync file still imports', () {
    // A file 1.1.0 writes carries the language with the other shared settings.
    final SyncFile made = SyncFile(
      createdAt: DateTime(2026, 12, 12),
      deviceId: 'device-a',
      deviceName: 'My PC',
      appVersion: '1.1.0',
      works: const <SyncWork>[],
      settings: const <String, String>{
        'app.language': 'en',
        'theme.mode': 'dark'
      },
    );
    final Map<String, Object?> json = made.toJson();
    expect((json['settings'] as Map<String, String>).keys,
        contains('app.language'));

    // A file from 1.0.0 has no language key at all, and still reads.
    final Map<String, Object?> old = <String, Object?>{
      'kind': kSyncKind,
      'version': kSyncVersion,
      'created_at': '2026-12-11T10:00:00.000Z',
      'device_id': 'device-b',
      'device_name': 'Old device',
      'app_version': '1.0.0',
      'settings': <String, Object?>{'theme.mode': 'light'},
      'works': <Object?>[
        <String, Object?>{
          'sync_id': 'sync-1',
          'ao3_id': '100-1',
          'title': 'A fic from the first release',
          'updated_at': '2026-12-11T09:00:00.000Z',
        },
      ],
      'downloads': <Object?>[],
      'positions': <Object?>[],
    };

    final SyncFile read = SyncFile.fromJson(old);

    expect(read.appVersion, '1.0.0');
    expect(read.works.single.toWork().title, 'A fic from the first release');
    expect(read.settings.containsKey('app.language'), isFalse);
  });

  test('1.1.0 does not offer itself again', () async {
    final UpdateService service = UpdateService(
      currentVersion: '1.1.0',
      client: _FakeClient(<String, Object?>{'tag_name': 'v1.1.0'}),
    );

    expect(await service.checkForUpdate(), isNull);
  });
}

/// Answers the release check with one given release, so no network is used.
class _FakeClient extends http.BaseClient {
  _FakeClient(this.release);

  final Map<String, Object?> release;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final List<int> body = utf8.encode(jsonEncode(release));
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      200,
      request: request,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}
