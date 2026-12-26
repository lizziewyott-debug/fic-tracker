/// Pure helpers for page-limited imports: labels and estimates.
///
/// Kept apart from the service so the UI and tests can use them without
/// touching AO3 or the database.
library;

import 'page_import_position.dart';

/// The saved position text shown in the import screen, the sync panel and
/// reports.
String importProgressText(
  ImportPosition position, {
  required int libraryCount,
}) {
  final String count = _thousands(libraryCount);
  if (position.finished) {
    final String pages = position.totalPages == null
        ? ''
        : ' ${position.totalPages} pages imported.';
    return 'Import finished.$pages $count bookmarks in your library.';
  }
  final int? total = position.totalPages;
  if (position.lastPage > 0 && total != null && total > 0) {
    final int start = (position.chunkStartPage ?? position.lastPage);
    final int left = position.pagesLeft;
    final String pageWord = left == 1 ? 'page' : 'pages';
    return 'Pages $start to ${position.lastPage} of $total imported. '
        '$left $pageWord left. $count bookmarks in your library.';
  }
  if (position.lastPage > 0) {
    return 'Imported through page ${position.lastPage}. '
        '$count bookmarks in your library.';
  }
  if (position.topPending) {
    return 'Checking new bookmarks at the top of the list. '
        '$count bookmarks in your library.';
  }
  return '$count bookmarks in your library.';
}

String _thousands(int value) => '$value'.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (Match _) => ',',
    );

/// The amount text used on buttons and in the setting.
String pagesPerImportChoiceLabel(int pagesPerImport) =>
    pagesPerImport <= 0 ? 'All' : '$pagesPerImport';

/// The label for the side rail Sync button and the Home attention button while
/// an import has pages left. It follows the chosen pages-per-import amount.
String continueImportLabel({
  required int pagesPerImport,
  int? pagesLeft,
  bool topPending = false,
}) {
  if (pagesPerImport <= 0) {
    return 'Continue import (all remaining)';
  }
  return 'Continue import '
      '($pagesPerImport page${pagesPerImport == 1 ? '' : 's'})';
}

/// A plain estimate before a run starts.
String importEstimateText(
  int pagesPerImport, {
  int? totalPages,
  int? lastPage,
}) {
  final int? pages = importPagesForRun(
    pagesPerImport: pagesPerImport,
    totalPages: totalPages,
    lastPage: lastPage,
  );
  if (pages == null) {
    return 'All remaining pages. Each page waits for the AO3 spacing, so the '
        'time depends on the page count.';
  }
  if (pages == 0) {
    return 'All pages are already imported.';
  }
  final Duration wait = importEstimateForPages(pages);
  final String word = pages == 1 ? 'page' : 'pages';
  final String request = pages == 1 ? 'request' : 'requests';
  return '$pages $word · $request at least '
      '${kEstimateSecondsPerRequest}s apart · ${formatImportEstimate(wait)}';
}
