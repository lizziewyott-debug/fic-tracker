/// Holds the library list state: the query, the loaded pages and the counts.
///
/// Paging keeps the screen quick with 10,000 works: only 200 rows are read at a
/// time, and more arrive when the list nears its end.
library;

import 'package:flutter/foundation.dart';

import '../../core/db/dao/work_dao.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/models/work_query.dart';

class LibraryController extends ChangeNotifier {
  LibraryController({
    required WorkDao dao,
    required ValueNotifier<int> revision,
  })  : _dao = dao,
        _revision = revision {
    _revision.addListener(_onLibraryChanged);
  }

  static const int pageSize = 200;

  final WorkDao _dao;
  final ValueNotifier<int> _revision;

  WorkQuery _query = const WorkQuery(limit: pageSize);
  List<Work> _works = <Work>[];
  List<String> _fandoms = <String>[];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _disposed = false;
  String? _error;
  int _requestId = 0;

  WorkQuery get query => _query;
  List<Work> get works => _works;
  List<String> get fandoms => _fandoms;
  int get total => _total;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  String? get error => _error;
  bool get hasMore => _works.length < _total;
  bool get isEmpty => !_loading && _works.isEmpty;

  Future<void> initialize() async {
    await _loadFandoms();
    await refresh();
  }

  Future<void> _loadFandoms() async {
    try {
      final List<String> names = await _dao.fandomNames(limit: 60);
      if (_disposed) {
        return;
      }
      _fandoms = names;
      notifyListeners();
    } on Object {
      // A missing fandom list only means the filter menu is empty.
    }
  }

  /// Changes the query and reads the first page again.
  Future<void> setQuery(WorkQuery next) async {
    _query = next.copyWith(limit: pageSize, offset: 0);
    _works = <Work>[];
    _total = 0;
    _loading = true;
    _error = null;
    notifyListeners();
    await refresh();
  }

  Future<void> setSearch(String text) {
    final String trimmed = text.trim();
    if ((_query.search ?? '') == trimmed) {
      return Future<void>.value();
    }
    return setQuery(
      trimmed.isEmpty
          ? _query.copyWith(clearSearch: true)
          : _query.copyWith(search: trimmed),
    );
  }

  Future<void> toggleStatus(ReadingStatus status) {
    final Set<ReadingStatus> next = Set<ReadingStatus>.of(_query.statuses);
    if (!next.remove(status)) {
      next.add(status);
    }
    return setQuery(_query.copyWith(statuses: next));
  }

  Future<void> toggleFandom(String fandom) {
    final Set<String> next = Set<String>.of(_query.fandoms);
    if (!next.remove(fandom)) {
      next.add(fandom);
    }
    return setQuery(_query.copyWith(fandoms: next));
  }

  Future<void> setFavoritesOnly(bool value) {
    return setQuery(_query.copyWith(favoritesOnly: value));
  }

  Future<void> setDownloadedOnly(bool value) {
    return setQuery(_query.copyWith(downloadedOnly: value));
  }

  Future<void> setShowDeleted(bool value) {
    return setQuery(_query.copyWith(showDeleted: value));
  }

  Future<void> setSort(WorkSort sort, {bool? ascending}) {
    return setQuery(_query.copyWith(sort: sort, ascending: ascending));
  }

  Future<void> clearFilters() async {
    _query = WorkQuery(
        sort: _query.sort, ascending: _query.ascending, limit: pageSize);
    _works = <Work>[];
    _total = 0;
    _loading = true;
    notifyListeners();
    await refresh();
  }

  Future<void> refresh() async {
    final int request = ++_requestId;
    _loading = _works.isEmpty;
    _error = null;
    if (!_disposed) {
      notifyListeners();
    }
    try {
      final WorkQuery page = _query.copyWith(limit: pageSize, offset: 0);
      final List<Work> rows = await _dao.list(page);
      final int count = await _dao.count(_query);
      if (_disposed || request != _requestId) {
        return;
      }
      _works = rows;
      _total = count;
    } on Object catch (error) {
      if (_disposed || request != _requestId) {
        return;
      }
      _error = 'The library could not be read: $error';
      _works = <Work>[];
      _total = 0;
    } finally {
      if (!_disposed && request == _requestId) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// Reads the next page. Safe to call often; it does nothing when busy or done.
  Future<void> loadMore() async {
    if (_loading || _loadingMore || !hasMore) {
      return;
    }
    final int request = _requestId;
    _loadingMore = true;
    notifyListeners();
    try {
      final List<Work> rows = await _dao.list(
        _query.copyWith(limit: pageSize, offset: _works.length),
      );
      if (_disposed || request != _requestId) {
        return;
      }
      _works = <Work>[..._works, ...rows];
      if (rows.isEmpty) {
        _total = _works.length;
      }
    } on Object catch (error) {
      if (!_disposed && request == _requestId) {
        _error = 'More works could not be read: $error';
      }
    } finally {
      if (!_disposed && request == _requestId) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  void _onLibraryChanged() {
    if (_disposed) {
      return;
    }
    _loadFandoms();
    refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision.removeListener(_onLibraryChanged);
    super.dispose();
  }
}
