/// Where downloaded files go, and what they are called.
///
/// Two rules live here:
/// - a new file gets a new name, so an older copy is never overwritten;
/// - a name is safe for Windows and Android, so a work title cannot break a
///   folder.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/enums.dart';

class DownloadPaths {
  const DownloadPaths._();

  /// The app's own downloads folder, used until I pick another one.
  static Directory defaultFolder(String root) =>
      Directory(p.join(root, 'downloads'));

  /// The folder my files go in. A chosen folder wins over the default.
  static Directory resolve({required String root, required String chosen}) {
    final String clean = chosen.trim();
    if (clean.isEmpty) {
      return defaultFolder(root);
    }
    return Directory(clean);
  }

  /// One folder per work, so copies of one story stay together.
  static Directory workFolder(Directory base, String workKey) =>
      Directory(p.join(base.path, safeName(workKey, maxLength: 24)));

  /// A file name that never clashes with an older copy of the same work.
  ///
  /// The stamp goes first, so files sort by date in a file browser.
  static String fileName({
    required String title,
    required DownloadFormat format,
    required DateTime at,
  }) {
    final String stamp = '${at.year.toString().padLeft(4, '0')}'
        '-${at.month.toString().padLeft(2, '0')}'
        '-${at.day.toString().padLeft(2, '0')} '
        '${at.hour.toString().padLeft(2, '0')}'
        '${at.minute.toString().padLeft(2, '0')}'
        '${at.second.toString().padLeft(2, '0')}';
    final String name = safeName(title, maxLength: 70);
    return '$stamp $name.${format.extension}';
  }

  /// A name that is safe on Windows and Android.
  ///
  /// Windows forbids these characters, and a name may not end with a dot or a
  /// space. Reserved device names get a leading underscore.
  static String safeName(String text, {int maxLength = 60}) {
    String name = text
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty) {
      name = 'work';
    }
    if (name.length > maxLength) {
      name = name.substring(0, maxLength).trim();
    }
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) {
      name = 'work';
    }
    const Set<String> reserved = <String>{
      'con',
      'prn',
      'aux',
      'nul',
      'com1',
      'com2',
      'com3',
      'com4',
      'com5',
      'com6',
      'com7',
      'com8',
      'com9',
      'lpt1',
      'lpt2',
      'lpt3',
      'lpt4',
      'lpt5',
      'lpt6',
      'lpt7',
      'lpt8',
      'lpt9',
    };
    if (reserved.contains(name.toLowerCase())) {
      name = '_$name';
    }
    return name;
  }

  /// The key a work's folder uses: its AO3 id, or its library id.
  static String workKey({String? ao3Id, int? workId}) {
    final String id = (ao3Id ?? '').trim();
    if (id.isNotEmpty) {
      return id;
    }
    return 'work-${workId ?? 0}';
  }
}
