/// Checking, one work at a time, whether AO3 still shows it.
///
/// The rules kept here:
/// - one request per work, through the same queue as every other read, so it is
///   one request at a time and at least 5 seconds apart;
/// - AO3's "retry later" is obeyed and said in plain words;
/// - nothing is posted, and no work, bookmark, note or tag is ever deleted;
/// - a work found gone is only recorded here. The work is not changed, so it
///   stays in the library with its bookmark, notes and tags.
library;

import '../../models/work.dart';
import '../extras/work_extras_service.dart';
import '../fetch/page_source.dart';
import '../fetch/request_gate.dart';
import '../parse/parsed.dart';
import 'gone_check.dart';

/// Reads one work's page and records what it saw.
class GoneCheckService {
  GoneCheckService({
    required Future<ParsedWorkDetails> Function(String ao3Id) readPage,
    required GoneCheckStore store,
  })  : _readPage = readPage,
        _store = store;

  final Future<ParsedWorkDetails> Function(String ao3Id) _readPage;
  final GoneCheckStore _store;

  /// Checks one work and saves the result. Always saves a result unless the
  /// work has no AO3 link or is not saved yet.
  Future<GoneCheck> check(Work work) async {
    final int? id = work.id;
    if (id == null) {
      return GoneCheck(
        status: GoneStatus.couldNotCheck,
        checkedAt: DateTime.now(),
        reason: 'This work is not saved in your library yet.',
      );
    }
    final String ao3Id = (work.ao3Id ?? '').trim();
    if (ao3Id.isEmpty) {
      return GoneCheck(
        status: GoneStatus.couldNotCheck,
        checkedAt: DateTime.now(),
        reason: 'This work has no AO3 link, so there is nothing to check.',
      );
    }

    final ParsedWorkDetails details;
    try {
      details = await _readPage(ao3Id);
    } on Ao3NotFound {
      return _markGone(id);
    } on Ao3Blocked {
      return _couldNot(
        id,
        'AO3 refused this request. Wait a while, then check again. Nothing '
        'was changed.',
      );
    } on Ao3SessionLimit {
      return _couldNot(
        id,
        'This app session reached its AO3 request limit. Open Fic Tracker '
        'again, then check again.',
      );
    } on Ao3RateLimited catch (error) {
      return _couldNot(id, WorkExtrasService.retryMessage(error));
    } on Ao3Challenge {
      return _couldNot(
        id,
        'AO3 asked for a browser check. Finish it in the app, then check '
        'again. Nothing was changed.',
      );
    } on Ao3NeedsSignIn {
      return _couldNot(
        id,
        'AO3 needs you to sign in again. Open Settings, then AO3.',
      );
    } on Ao3NetworkError catch (error) {
      return _couldNot(id, 'The page did not come through. ${error.message}');
    } on Ao3ParseException {
      return _couldNot(
        id,
        'This page did not look like a work page. AO3 may have changed it.',
      );
    } on Object {
      // Any other trouble is still only a failed check. The work is not marked
      // gone, and nothing is changed.
      return _couldNot(
        id,
        'Something went wrong while checking. Nothing was changed.',
      );
    }

    if (details.isDeleted || details.title.trim().isEmpty) {
      return _markGone(id);
    }

    // AO3 showed the work, so it is not gone. The work itself is not changed.
    final GoneCheck check = GoneCheck(
      status: GoneStatus.stillThere,
      checkedAt: DateTime.now(),
    );
    await _store.save(id, check);
    return check;
  }

  Future<GoneCheck> _markGone(int id) async {
    // Only the check is saved. The work is not changed or hidden.
    final GoneCheck check = GoneCheck(
      status: GoneStatus.gone,
      checkedAt: DateTime.now(),
    );
    await _store.save(id, check);
    return check;
  }

  Future<GoneCheck> _couldNot(int id, String reason) async {
    final GoneCheck check = GoneCheck(
      status: GoneStatus.couldNotCheck,
      checkedAt: DateTime.now(),
      reason: reason,
    );
    await _store.save(id, check);
    return check;
  }
}
