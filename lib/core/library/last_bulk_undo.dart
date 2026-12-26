/// The newest bulk change in this session, kept so Home can offer Undo.
///
/// It lives only in memory: closing the app clears it. Nothing is changed on
/// AO3, and an Undo only puts back the values the batch changed.
library;

import 'bulk_edit.dart';

class LastBulkUndo {
  LastBulkUndo._();

  static BulkUndo? _current;

  /// The newest undo, or null when there is none in this session.
  static BulkUndo? get current => _current;

  static void remember(BulkUndo? undo) {
    if (undo != null) {
      _current = undo;
    }
  }

  static void clear() {
    _current = null;
  }

  /// Runs the newest undo. True when something was put back.
  static Future<bool> run() async {
    final BulkUndo? undo = _current;
    if (undo == null) {
      return false;
    }
    await undo.apply();
    _current = null;
    return true;
  }
}
