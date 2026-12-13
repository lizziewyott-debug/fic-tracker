/// The audio file I choose for a fic, and where I stopped listening.
///
/// Fic Tracker never downloads a podfic from another site. I pick a file I
/// already own with my own file picker, and the app only plays that file.
///
/// The file path is about this device, so it stays in the library only: the
/// sync file never carries it.
library;

import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';

class PodficTrack {
  const PodficTrack({
    required this.workId,
    required this.filePath,
    this.title,
    this.positionMs = 0,
    this.speed = 1.0,
    this.updatedAt,
  });

  final int workId;
  final String filePath;
  final String? title;
  final int positionMs;
  final double speed;
  final DateTime? updatedAt;

  String get fileName {
    final int cut = filePath.replaceAll('\\', '/').lastIndexOf('/');
    return cut < 0 ? filePath : filePath.substring(cut + 1);
  }

  PodficTrack copyWith({
    String? filePath,
    String? title,
    int? positionMs,
    double? speed,
  }) =>
      PodficTrack(
        workId: workId,
        filePath: filePath ?? this.filePath,
        title: title ?? this.title,
        positionMs: positionMs ?? this.positionMs,
        speed: speed ?? this.speed,
        updatedAt: DateTime.now(),
      );
}

class PodficStore {
  PodficStore(Database db)
      : _db = db,
        _app = null;

  PodficStore.fromAppDatabase(AppDatabase app)
      : _db = null,
        _app = app;

  final Database? _db;
  final AppDatabase? _app;

  Database get _database => _db ?? _app!.db;

  Future<PodficTrack?> of(int workId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'podfic',
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final Map<String, Object?> row = rows.first;
    return PodficTrack(
      workId: (row['work_id'] as num?)?.toInt() ?? workId,
      filePath: (row['file_path'] as String?) ?? '',
      title: row['title'] as String?,
      positionMs: (row['position_ms'] as num?)?.toInt() ?? 0,
      speed: ((row['speed'] as num?)?.toDouble() ?? 1).clamp(0.5, 3.0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['updated_at'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  /// Attaches a file I chose. Attaching another file replaces the path but
  /// keeps the listening speed; the old file is not deleted.
  Future<void> attach(int workId, String filePath, {String? title}) async {
    final PodficTrack? before = await of(workId);
    await _database.insert(
      'podfic',
      <String, Object?>{
        'work_id': workId,
        'file_path': filePath,
        'title': title,
        'position_ms': 0,
        'speed': before?.speed ?? 1.0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes the record. The audio file stays where I keep it.
  Future<void> detach(int workId) async {
    await _database
        .delete('podfic', where: 'work_id = ?', whereArgs: <Object?>[workId]);
  }

  Future<void> savePosition(int workId, int positionMs) async {
    await _database.update(
      'podfic',
      <String, Object?>{
        'position_ms': positionMs < 0 ? 0 : positionMs,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }

  Future<void> saveSpeed(int workId, double speed) async {
    await _database.update(
      'podfic',
      <String, Object?>{
        'speed': speed.clamp(0.5, 3.0),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'work_id = ?',
      whereArgs: <Object?>[workId],
    );
  }
}
