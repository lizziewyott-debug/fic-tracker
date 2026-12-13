/// The place list for backups: it lives on the device, not in the library.
library;

import 'dart:io';

import 'package:fic_tracker/core/backup/backup_locations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_support.dart';

void main() {
  test('a new profile has the device place only', () async {
    final Directory root =
        await Directory.systemTemp.createTemp('fic_locations_');
    addTearDown(() => root.delete(recursive: true));

    final BackupLocationStore store =
        BackupLocationStore(rootFolder: root.path);
    final List<BackupLocation> places = await store.load();

    expect(places.length, 1);
    expect(places.first.isDevice, isTrue);
    expect(places.first.enabled, isTrue);
    expect(places.first.keepCount, 10);
  });

  test('a folder is added, kept after a reload and can be removed', () async {
    final Directory root =
        await Directory.systemTemp.createTemp('fic_locations_');
    addTearDown(() => root.delete(recursive: true));
    final Directory cloud = Directory(p.join(root.path, 'OneDrive', 'Fics'));
    await cloud.create(recursive: true);

    final BackupLocationStore store =
        BackupLocationStore(rootFolder: root.path);
    final BackupLocation place = await store.add(
      name: 'OneDrive',
      kind: BackupPlace.folder,
      path: cloud.path,
      keepCount: 3,
    );

    List<BackupLocation> places = await store.load();
    expect(places.length, 2);
    expect(places.last.name, 'OneDrive');
    expect(places.last.path, cloud.path);
    expect(places.last.keepCount, 3);

    await store.markSuccess(place.id, DateTime.now());
    await store.markFailure(place.id, 'offline', DateTime.now());
    places = await store.load();
    final BackupLocation saved =
        places.firstWhere((BackupLocation item) => item.id == place.id);
    expect(saved.lastSuccessAt, isNotNull);
    expect(saved.failures, 1);
    expect(saved.lastError, 'offline');

    await store.markSuccess(place.id, DateTime.now());
    places = await store.load();
    final BackupLocation good =
        places.firstWhere((BackupLocation item) => item.id == place.id);
    expect(good.failures, 0);
    expect(good.lastError, isNull);

    await store.remove(place.id);
    places = await store.load();
    expect(places.length, 1);
    expect(places.first.isDevice, isTrue);
  });

  test('the device place cannot be removed', () async {
    final Directory root =
        await Directory.systemTemp.createTemp('fic_locations_');
    addTearDown(() => root.delete(recursive: true));
    final BackupLocationStore store =
        BackupLocationStore(rootFolder: root.path);

    await store.remove(BackupLocation.deviceId);
    expect((await store.load()).length, 1);
  });

  test('a damaged place file falls back to the device place', () async {
    final Directory root =
        await Directory.systemTemp.createTemp('fic_locations_');
    addTearDown(() => root.delete(recursive: true));
    await File(p.join(root.path, 'backup-locations.json'))
        .writeAsString('not json at all');

    final BackupLocationStore store =
        BackupLocationStore(rootFolder: root.path);
    final List<BackupLocation> places = await store.load();
    expect(places.length, 1);
    expect(places.first.isDevice, isTrue);
  });

  test('a folder path never enters the library settings', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final Directory cloud =
        Directory(p.join(library.directory.path, 'Dropbox', 'Fics'));
    await cloud.create(recursive: true);

    final BackupLocationStore store =
        BackupLocationStore(rootFolder: library.directory.path);
    await store.add(
      name: 'Dropbox',
      kind: BackupPlace.folder,
      path: cloud.path,
    );

    final Map<String, String> settings = await library.settings.readAll();
    expect(
      settings.values.any((String value) => value.contains(cloud.path)),
      isFalse,
      reason: 'a backup or sync file reads the settings table, so no path may '
          'be there',
    );
  });
}
