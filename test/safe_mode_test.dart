/// Safe mode: off by default, offered after two unfinished starts, and easy to
/// leave.
library;

import 'dart:io';

import 'package:fic_tracker/core/safety/safe_mode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('safe mode is off and the count starts at zero', () async {
    final Directory root = await Directory.systemTemp.createTemp('fic_safe_');
    addTearDown(() => root.delete(recursive: true));
    final SafeModeStore store = SafeModeStore(rootFolder: root.path);

    expect(await store.isOn(), isFalse);
    expect(await store.unfinishedStarts(), 0);
    expect(await store.shouldOffer(), isFalse);
  });

  test('two unfinished starts offer safe mode, a good start clears them',
      () async {
    final Directory root = await Directory.systemTemp.createTemp('fic_safe_');
    addTearDown(() => root.delete(recursive: true));
    final SafeModeStore store = SafeModeStore(rootFolder: root.path);

    expect(await store.markOpenStarted(), 1);
    expect(await store.shouldOffer(), isFalse);
    expect(await store.markOpenStarted(), 2);
    expect(await store.shouldOffer(), isTrue);

    await store.markOpenedOk();
    expect(await store.unfinishedStarts(), 0);
    expect(await store.shouldOffer(), isFalse);
  });

  test('safe mode can be turned on and off, and the file is on the device',
      () async {
    final Directory root = await Directory.systemTemp.createTemp('fic_safe_');
    addTearDown(() => root.delete(recursive: true));
    final SafeModeStore store = SafeModeStore(rootFolder: root.path);

    await store.setOn(true);
    expect(await store.isOn(), isTrue);
    expect(File('${root.path}/safe-mode.json').existsSync(), isTrue);

    await store.markOpenStarted();
    await store.setOn(false);
    expect(await store.isOn(), isFalse);
    expect(await store.unfinishedStarts(), 0);
  });
}
