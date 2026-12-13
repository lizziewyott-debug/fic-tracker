/// Safe mode: open the app with the parts that run on their own switched off.
///
/// Safe mode starts no syncing, no background timer, no automatic download and
/// no add-on, so a problem can be looked at without the app changing anything
/// underneath. A backup can still be restored from it.
///
/// The app also counts starts that did not finish. After two in a row it
/// offers safe mode, so a crash loop has a way out.
///
/// The file lives in the profile folder, never in the library database.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class SafeModeStore {
  SafeModeStore({
    required this.rootFolder,
    this.fileName = 'safe-mode.json',
  });

  final String rootFolder;
  final String fileName;

  String get filePath => p.join(rootFolder, fileName);

  Future<bool> isOn() async => (await _read())['on'] == true;

  Future<void> setOn(bool value) async {
    final Map<String, Object?> data = await _read();
    data['on'] = value;
    data['updatedAt'] = DateTime.now().toUtc().toIso8601String();
    if (!value) {
      data['unfinishedStarts'] = 0;
    }
    await _write(data);
  }

  /// How many starts did not reach a working library.
  Future<int> unfinishedStarts() async =>
      ((await _read())['unfinishedStarts'] as num?)?.toInt() ?? 0;

  /// Counts this start as unfinished until [markOpenedOk] says otherwise.
  Future<int> markOpenStarted() async {
    final Map<String, Object?> data = await _read();
    final int next = (((data['unfinishedStarts'] as num?)?.toInt()) ?? 0) + 1;
    data['unfinishedStarts'] = next;
    data['lastStartAt'] = DateTime.now().toUtc().toIso8601String();
    await _write(data);
    return next;
  }

  /// The library opened, so the last start was not a crash.
  Future<void> markOpenedOk() async {
    final Map<String, Object?> data = await _read();
    if (data['unfinishedStarts'] == 0) {
      return;
    }
    data['unfinishedStarts'] = 0;
    await _write(data);
  }

  /// Two unfinished starts in a row are enough to offer safe mode.
  Future<bool> shouldOffer() async => await unfinishedStarts() >= 2;

  Future<void> clearCount() => markOpenedOk();

  Future<Map<String, Object?>> _read() async {
    final File file = File(filePath);
    if (!file.existsSync()) {
      return <String, Object?>{};
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, Object?>) {
        return Map<String, Object?>.from(decoded);
      }
    } on Object {
      // A damaged file only means safe mode is off and the count is zero.
    }
    return <String, Object?>{};
  }

  Future<void> _write(Map<String, Object?> data) async {
    await Directory(rootFolder).create(recursive: true);
    final File temp = File('$filePath.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      flush: true,
    );
    await temp.rename(filePath);
  }
}
