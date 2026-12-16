/// How far a page-by-page import has got.
///
/// The app reads only the page I am looking at in the built-in browser. This
/// records the last page it imported, so I can close the app and continue
/// later without starting again.
library;

import '../../db/dao/settings_dao.dart';

class PageImportProgress {
  const PageImportProgress({
    this.page = 0,
    this.totalPages,
    this.imported = 0,
    this.updatedAt,
  });

  /// The last page that was imported. Zero means nothing yet.
  final int page;

  /// How many bookmark pages AO3 said there are, when it said.
  final int? totalPages;

  /// Fics added or updated by the page-by-page import so far.
  final int imported;

  final DateTime? updatedAt;

  bool get started => page > 0;
}

/// What one read of the browser window gave.
class PageImportResult {
  const PageImportResult({
    required this.page,
    required this.seen,
    required this.added,
    this.totalPages,
    this.withTags = 0,
  });

  final int page;
  final int seen;

  /// Fics new to the library. Existing fics are merged, never replaced.
  final int added;
  final int? totalPages;

  /// Bookmarks on this page that have at least one bookmark tag.
  final int withTags;
}

/// Keeps the progress in the app's settings, so it survives a restart.
class PageImportStore {
  PageImportStore(this.settings);

  final SettingsDao settings;

  static const String pageKey = 'pageImport.page';
  static const String totalKey = 'pageImport.total';
  static const String importedKey = 'pageImport.imported';
  static const String updatedKey = 'pageImport.updatedAt';

  Future<PageImportProgress> load() async {
    final String? page = await settings.read(pageKey);
    final String? total = await settings.read(totalKey);
    final String? imported = await settings.read(importedKey);
    final String? updated = await settings.read(updatedKey);
    return PageImportProgress(
      page: int.tryParse(page ?? '') ?? 0,
      totalPages: int.tryParse(total ?? ''),
      imported: int.tryParse(imported ?? '') ?? 0,
      updatedAt: DateTime.tryParse(updated ?? ''),
    );
  }

  Future<void> save(PageImportProgress value) async {
    await settings.write(pageKey, '${value.page}');
    await settings.write(totalKey, '${value.totalPages ?? ''}');
    await settings.write(importedKey, '${value.imported}');
    await settings.write(
      updatedKey,
      (value.updatedAt ?? DateTime.now()).toIso8601String(),
    );
  }

  Future<void> clear() async {
    await settings.write(pageKey, '0');
    await settings.write(totalKey, '');
    await settings.write(importedKey, '0');
    await settings.write(updatedKey, '');
  }
}

/// One bookmark page, read from the browser window.
class PageSnapshot {
  const PageSnapshot({required this.url, required this.html});

  final String url;
  final String html;

  /// True for any AO3 bookmarks page, mine or a profile's.
  bool get isBookmarksPage {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) {
      return false;
    }
    if (!(uri.host == 'archiveofourown.org' ||
        uri.host.endsWith('.archiveofourown.org'))) {
      return false;
    }
    return uri.path.contains('/bookmarks');
  }
}
