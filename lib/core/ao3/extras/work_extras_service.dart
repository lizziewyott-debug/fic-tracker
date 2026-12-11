/// Reading AO3's numbers for one work, on my request.
///
/// The rule that matters here: this makes one request, through the same queue
/// as every other read in the app, so it is one request at a time and at least
/// 5 seconds apart. It never posts anything, and it never changes the work
/// beyond the numbers it read.
library;

import '../../models/work.dart';
import '../fetch/page_source.dart';
import '../parse/parsed.dart';
import 'work_extras.dart';

/// The extras could not be read, with a plain sentence for the screen.
class WorkExtrasError implements Exception {
  const WorkExtrasError(this.message);

  final String message;

  @override
  String toString() => message;
}

class WorkExtrasService {
  WorkExtrasService({
    required Future<ParsedWorkDetails> Function(String ao3Id) readPage,
    required WorkExtrasStore store,
  })  : _readPage = readPage,
        _store = store;

  final Future<ParsedWorkDetails> Function(String ao3Id) _readPage;
  final WorkExtrasStore _store;

  /// Reads the work's page once and keeps the numbers. Throws
  /// [WorkExtrasError] with a plain sentence when it cannot.
  Future<WorkExtras> refresh(Work work) async {
    final int? id = work.id;
    final String ao3Id = (work.ao3Id ?? '').trim();
    if (id == null) {
      throw const WorkExtrasError(
          'This work is not saved in your library yet.');
    }
    if (ao3Id.isEmpty) {
      throw const WorkExtrasError(
        'This work has no AO3 link, so there are no AO3 numbers to read.',
      );
    }

    final ParsedWorkDetails details;
    try {
      details = await _readPage(ao3Id);
    } on Ao3RateLimited catch (error) {
      throw WorkExtrasError(retryMessage(error));
    } on Ao3NeedsSignIn {
      throw const WorkExtrasError(
        'AO3 needs you to sign in again. Open Settings, then AO3.',
      );
    } on Ao3NotFound {
      throw const WorkExtrasError(
        'AO3 does not show this work. The work stays in your library.',
      );
    } on Ao3NetworkError catch (error) {
      throw WorkExtrasError(
        'The page did not come through. ${error.message}',
      );
    } on Ao3ParseException {
      throw const WorkExtrasError(
        'This page did not look like a work page. AO3 may have changed it.',
      );
    }

    if (details.isDeleted || details.title.trim().isEmpty) {
      throw const WorkExtrasError(
        'AO3 does not show this work. The work stays in your library.',
      );
    }

    final WorkExtras extras = WorkExtras(
      kudos: details.kudos,
      hits: details.hits,
      bookmarks: details.bookmarks,
      comments: details.comments,
      collections: details.collections,
      chaptersPosted: details.chaptersPosted,
      chaptersTotal: details.chaptersTotal,
      lastUpdated: details.lastUpdated,
      fetchedAt: DateTime.now(),
    );
    await _store.saveStats(id, extras);
    return extras;
  }

  /// What to say when AO3 asks the app to wait.
  static String retryMessage(Ao3RateLimited error) {
    final Duration? wait = error.retryAfter;
    if (wait == null || wait.inSeconds <= 0) {
      return 'AO3 asked the app to wait a moment. Try again later.';
    }
    if (wait.inSeconds < 60) {
      return 'AO3 asked the app to wait ${wait.inSeconds} seconds. '
          'Try again then.';
    }
    final int minutes = (wait.inSeconds / 60).ceil();
    return 'AO3 asked the app to wait about $minutes minutes. Try again then.';
  }
}
