/// Which fics I ticked, on any screen that lists fics.
///
/// The selection keeps its fics while I scroll, search or change a filter. It
/// only holds ids, so 10,000 ticks cost almost nothing.
library;

import 'package:flutter/foundation.dart';

class SelectionModel extends ChangeNotifier {
  final Set<int> _ids = <int>{};
  List<int> _visible = const <int>[];
  int? _anchor;

  /// The fics I ticked.
  Set<int> get ids => Set<int>.unmodifiable(_ids);

  int get count => _ids.length;
  bool get isActive => _ids.isNotEmpty;

  /// The fic where a range starts. It is the last one I tapped.
  int? get anchor => _anchor;

  bool contains(int id) => _ids.contains(id);

  /// Tells the model the order of the fics on screen, so a range and
  /// "select all" follow what I see.
  void setVisible(List<int> ids) {
    if (listEquals(_visible, ids)) {
      return;
    }
    _visible = List<int>.unmodifiable(ids);
  }

  /// Ticks or unticks one fic. This is the plain tap.
  void toggle(int id) {
    if (!_ids.remove(id)) {
      _ids.add(id);
    }
    _anchor = id;
    notifyListeners();
  }

  void selectOnly(int id) {
    _ids
      ..clear()
      ..add(id);
    _anchor = id;
    notifyListeners();
  }

  void add(int id) {
    if (_ids.add(id)) {
      _anchor = id;
      notifyListeners();
    }
  }

  void remove(int id) {
    if (_ids.remove(id)) {
      notifyListeners();
    }
  }

  /// Ticks every fic from the anchor to [id], in the order on screen.
  ///
  /// A range with no anchor ticks only [id]. A fic that is not on screen ends
  /// the range at the nearest fic that is.
  void selectRangeTo(int id) {
    final int? start = _anchor;
    if (start == null) {
      selectOnly(id);
      return;
    }
    final int from = _visible.indexOf(start);
    final int to = _visible.indexOf(id);
    if (from < 0 || to < 0) {
      _ids.add(id);
      notifyListeners();
      return;
    }
    final int low = from < to ? from : to;
    final int high = from < to ? to : from;
    for (int i = low; i <= high; i++) {
      _ids.add(_visible[i]);
    }
    notifyListeners();
  }

  /// Ticks everything on screen.
  void selectAllVisible() {
    if (_visible.isEmpty) {
      return;
    }
    _ids.addAll(_visible);
    _anchor = _visible.last;
    notifyListeners();
  }

  /// Ticks the ids a filter matched, including fics not on screen.
  void selectMatching(List<int> ids) {
    _ids
      ..clear()
      ..addAll(ids);
    _anchor = ids.isEmpty ? null : ids.last;
    notifyListeners();
  }

  /// Unticks the ids that are no longer in the list, after a filter change.
  ///
  /// A selection made with "select all in this list" keeps its fics even when
  /// they leave the screen, so this is only used when a screen says so.
  void keepOnly(Set<int> ids) {
    final int before = _ids.length;
    _ids.removeWhere((int id) => !ids.contains(id));
    if (_ids.length != before) {
      notifyListeners();
    }
  }

  void clear() {
    if (_ids.isEmpty) {
      return;
    }
    _ids.clear();
    _anchor = null;
    notifyListeners();
  }

  /// The ticked ids in the order they appear on screen, then the rest.
  List<int> orderedIds() {
    final List<int> out = <int>[];
    for (final int id in _visible) {
      if (_ids.contains(id)) {
        out.add(id);
      }
    }
    for (final int id in _ids) {
      if (!out.contains(id)) {
        out.add(id);
      }
    }
    return out;
  }
}
