/// The podfic record: the file I chose, my place, my speed.
library;

import 'package:fic_tracker/core/podfic/podfic_store.dart';
import 'package:fic_tracker/core/seed/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  test('a file is attached, remembered and detached without deleting it',
      () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 71).first);
    final PodficStore store = PodficStore.fromAppDatabase(library.database);

    expect(await store.of(id), isNull);

    await store.attach(id, '/music/fandom/podfic.mp3', title: 'Podfic');
    PodficTrack? track = await store.of(id);
    expect(track, isNotNull);
    expect(track!.fileName, 'podfic.mp3');
    expect(track.positionMs, 0);
    expect(track.speed, 1.0);

    await store.savePosition(id, 123000);
    await store.saveSpeed(id, 1.5);
    track = await store.of(id);
    expect(track!.positionMs, 123000);
    expect(track.speed, 1.5);

    await store.detach(id);
    expect(await store.of(id), isNull);
  });

  test('the speed stays inside the allowed range', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 72).first);
    final PodficStore store = PodficStore.fromAppDatabase(library.database);
    await store.attach(id, '/audio/a.m4b');

    await store.saveSpeed(id, 9);
    expect((await store.of(id))!.speed, 3.0);
    await store.saveSpeed(id, 0.1);
    expect((await store.of(id))!.speed, 0.5);
  });

  test('a new file keeps the speed and starts at the beginning', () async {
    final TestLibrary library = await TestLibrary.open();
    addTearDown(library.dispose);
    final int id = await library.workDao
        .insert(SampleData.generate(1, randomSeed: 73).first);
    final PodficStore store = PodficStore.fromAppDatabase(library.database);

    await store.attach(id, '/audio/first.mp3');
    await store.saveSpeed(id, 1.25);
    await store.savePosition(id, 5000);
    await store.attach(id, '/audio/second.mp3');

    final PodficTrack track = (await store.of(id))!;
    expect(track.fileName, 'second.mp3');
    expect(track.positionMs, 0);
    expect(track.speed, 1.25);
  });
}
