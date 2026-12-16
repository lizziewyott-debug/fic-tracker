/// Where my edited bookmark tags or bookmark note differ from AO3's.
///
/// The app keeps my value. It also keeps AO3's new value and shows both, so I
/// can choose. Nothing is overwritten without my choice.
library;

class BookmarkConflict {
  const BookmarkConflict({
    required this.workId,
    required this.field,
    this.mine,
    this.theirs,
    this.createdAt,
  });

  /// The bookmark tag list differs.
  static const String tagsField = 'bookmark_tags';

  /// The bookmark note differs.
  static const String notesField = 'bookmark_notes';

  final int workId;

  /// [tagsField] or [notesField].
  final String field;

  /// My edited text. For tags this is a JSON list of names.
  final String? mine;

  /// AO3's text. For tags this is a JSON list of names.
  final String? theirs;

  final DateTime? createdAt;

  bool get isTags => field == tagsField;

  @override
  String toString() => 'BookmarkConflict($workId, $field)';
}
