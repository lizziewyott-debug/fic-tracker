/// Remembers how far an automatic bookmark import got.
///
/// The last finished page, the AO3 page count and the running totals are kept
/// in the settings table. A stopped or failed import keeps them, so the next
/// import continues from the next page instead of starting again.
library;

import '../db/dao/settings_dao.dart';

class BookmarkImportProgress {
  const BookmarkImportProgress({
    this.page = 0,
    this.totalPages,
    this.seen = 0,
    this.withTags = 0,
    this.updatedAt,
  });

  /// The last page that was fully read. Zero means nothing yet.
  final int page;

  /// How many bookmark pages AO3 said there are, when it said.
  final int? totalPages;

  /// Bookmarks read so far in this import.
  final int seen;

  /// Bookmarks read so far that have at least one bookmark tag.
  final int withTags;

  final DateTime? updatedAt;

  bool get started => page > 0;
}

class BookmarkImportStore {
  BookmarkImportStore(this.settings);

  final SettingsDao settings;

  static const String pageKey = 'bookmarkImport.page';
  static const String totalKey = 'bookmarkImport.total';
  static const String seenKey = 'bookmarkImport.seen';
  static const String withTagsKey = 'bookmarkImport.withTags';
  static const String updatedKey = 'bookmarkImport.updatedAt';

  Future<BookmarkImportProgress> load() async {
    final String? page = await settings.read(pageKey);
    final String? total = await settings.read(totalKey);
    final String? seen = await settings.read(seenKey);
    final String? withTags = await settings.read(withTagsKey);
    final String? updated = await settings.read(updatedKey);
    return BookmarkImportProgress(
      page: int.tryParse(page ?? '') ?? 0,
      totalPages: int.tryParse(total ?? ''),
      seen: int.tryParse(seen ?? '') ?? 0,
      withTags: int.tryParse(withTags ?? '') ?? 0,
      updatedAt: DateTime.tryParse(updated ?? ''),
    );
  }

  Future<void> save(BookmarkImportProgress value) async {
    await settings.write(pageKey, '${value.page}');
    await settings.write(totalKey, '${value.totalPages ?? ''}');
    await settings.write(seenKey, '${value.seen}');
    await settings.write(withTagsKey, '${value.withTags}');
    await settings.write(
      updatedKey,
      (value.updatedAt ?? DateTime.now()).toIso8601String(),
    );
  }

  Future<void> clear() async {
    await settings.write(pageKey, '0');
    await settings.write(totalKey, '');
    await settings.write(seenKey, '0');
    await settings.write(withTagsKey, '0');
    await settings.write(updatedKey, '');
  }
}
