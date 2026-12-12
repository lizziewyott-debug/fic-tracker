/// An author's works, with my own markers next to each fic.
///
/// The page is read only when the catalog screen opens or I ask for the next
/// page. The read goes through [SyncService], so it is one AO3 request at a
/// time, at least 5 seconds apart, and AO3's "retry later" is obeyed. Nothing
/// is changed on AO3 or in the library.
library;

import '../db/dao/work_dao.dart';
import '../models/enums.dart';
import '../models/work.dart';
import '../sync/sync_service.dart';
import 'parse/author_page.dart';

/// One fic in the catalog, with what my library says about it.
class AuthorCatalogRow {
  const AuthorCatalogRow({
    required this.item,
    required this.inLibrary,
    required this.isRead,
    this.gone = false,
    this.workId,
  });

  final AuthorPageItem item;

  /// True when the fic is already in my library.
  final bool inLibrary;

  /// True when I finished it, or reached its last chapter.
  final bool isRead;

  /// True when AO3 no longer shows the fic. The library entry stays.
  final bool gone;

  /// The library row, for opening the fic's own page.
  final int? workId;
}

/// One page of an author's catalog.
class AuthorCatalogPage {
  const AuthorCatalogPage({
    required this.authorName,
    this.rows = const <AuthorCatalogRow>[],
    this.hasNextPage = false,
    this.notFound = false,
  });

  final String authorName;
  final List<AuthorCatalogRow> rows;
  final bool hasNextPage;

  /// True when AO3 says it cannot find this author.
  final bool notFound;
}

/// Reads an author's catalog and adds my markers.
class AuthorCatalog {
  AuthorCatalog({
    required SyncService sync,
    required WorkDao works,
    AuthorPageParser parser = const AuthorPageParser(),
  })  : _sync = sync,
        _works = works,
        _parser = parser;

  final SyncService _sync;
  final WorkDao _works;
  final AuthorPageParser _parser;

  /// Reads one page. This is the only place that asks AO3 for a page.
  ///
  /// AO3 errors are passed on unchanged, so the screen can say what happened
  /// in plain words.
  Future<AuthorCatalogPage> load(String authorName, {int page = 1}) async {
    final String html =
        await _sync.readAuthorCatalogPage(authorName, page: page);
    final ParsedAuthorPage parsed = _parser.parse(html);
    final List<AuthorCatalogRow> rows = <AuthorCatalogRow>[];
    for (final AuthorPageItem item in parsed.items) {
      final Work? work = await _works.findByAo3Id(item.ao3Id);
      rows.add(
        AuthorCatalogRow(
          item: item,
          inLibrary: work != null,
          isRead: work != null && _isRead(work),
          gone: work?.isDeletedOnAo3 ?? false,
          workId: work?.id,
        ),
      );
    }
    return AuthorCatalogPage(
      authorName: parsed.authorName.isEmpty ? authorName : parsed.authorName,
      rows: rows,
      hasNextPage: parsed.hasNextPage,
      notFound: parsed.notFound,
    );
  }

  static bool _isRead(Work work) {
    if (work.readingStatus == ReadingStatus.read) {
      return true;
    }
    final int? total = work.chaptersTotal;
    final int? at = work.currentChapter;
    return total != null && total > 0 && at != null && at >= total;
  }
}
