/// Tests for the shared settings map helper used by four small stores.
library;

import 'package:fic_tracker/core/settings/json_map_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestLibrary library;

  setUp(() async {
    library = await TestLibrary.open();
  });

  tearDown(() async {
    await library.dispose();
  });

  test('a damaged line gives an empty map and never throws', () async {
    final JsonMapStore store = JsonMapStore(library.settings, 'test.map');
    await library.settings.write('test.map', '{not json');

    expect(await store.read(), isEmpty);

    await library.settings.write('test.map', '[]');
    expect(await store.read(), isEmpty);
  });

  test('one entry is saved and removed', () async {
    final JsonMapStore store = JsonMapStore(library.settings, 'test.map');

    await store.put('4', <String, Object?>{'a': 1});
    expect((await store.read())['4'], <String, Object?>{'a': 1});

    await store.remove('4');
    expect(await store.read(), isEmpty);
  });

  test('a write that changes nothing leaves the line alone', () async {
    final JsonMapStore store = JsonMapStore(library.settings, 'test.map');
    await store.put('1', 'one');
    final String first = (await library.settings.read('test.map'))!;

    await store.put('1', 'one');

    expect(await library.settings.read('test.map'), first);
  });

  test('prune drops works that left and keeps other keys', () async {
    final JsonMapStore store = JsonMapStore(library.settings, 'test.map');
    await store.put('1', 'one');
    await store.put('2', 'two');
    await store.put('settings', 'kept');

    await store.prune(<int>{2});

    final Map<String, Object?> left = await store.read();
    expect(left.keys, <String>['2', 'settings']);
  });
}
