/// Demo mode: a made-up library for screenshots, a tutorial or a bug report.
///
/// The demo library is its own folder, under the app's own folder but away
/// from every profile. Turning demo mode on makes that folder again from
/// nothing and fills it with made-up works. My own library is never opened,
/// never copied and never written, so demo mode cannot change it.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/app_database.dart';
import '../db/dao/work_dao.dart';
import '../models/work.dart';
import '../profiles/profile_store.dart';
import '../seed/sample_data.dart';

class DemoLibrary {
  /// The words the app shows for demo mode.
  static const String name = 'Demo library';

  /// How many made-up works the demo library holds.
  static const int workCount = 40;

  /// The folder for the demo library. It sits beside `profiles/`, not in it.
  static String rootFor(String appFolder) => p.join(appFolder, 'demo');

  /// A profile list whose whole root is the demo folder.
  static ProfileStore store(String appFolder) => ProfileStore(
        rootFolder: rootFor(appFolder),
        fileName: 'demo.json',
      );

  /// The id of the demo library. It is not "default", so the app treats the
  /// demo library as a different library from my own and rebuilds the screens.
  static const String id = 'demo';

  /// The one profile of the demo library.
  static Profile profile() => Profile(
        id: id,
        name: name,
        createdAt: DateTime.now(),
      );

  /// Removes an old demo library and makes the folder empty again.
  ///
  /// Only the demo folder is touched. A path outside the app's own folder, or
  /// the app folder itself, is refused, so a mistake cannot clear a library.
  static Future<String> freshRoot(String appFolder) async {
    final String root = rootFor(appFolder);
    if (!p.isWithin(appFolder, root)) {
      throw StateError('The demo folder must sit inside the app folder.');
    }
    final Directory dir = Directory(root);
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
    await dir.create(recursive: true);
    return root;
  }

  /// Fills an empty demo library with made-up works.
  ///
  /// The works are the same every time, so two screenshots of demo mode show
  /// the same library. Nothing here reads or writes my own data.
  static Future<int> fill(AppDatabase database, {int count = workCount}) async {
    final WorkDao dao = WorkDao.fromAppDatabase(database);
    final List<Work> works = SampleData.generate(
      count,
      randomSeed: 4242,
      source: WorkSources.demo,
    );
    await dao.insertMany(works);
    return works.length;
  }
}
