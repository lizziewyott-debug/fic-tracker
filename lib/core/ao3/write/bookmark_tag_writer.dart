/// Changes the tags on my own bookmark, and nothing else on AO3.
///
/// The rules from MASTER_PROMPT.md:
/// - this is the only change the app may make to my AO3 account;
/// - only my bookmark tags change: the notes, collections, private and rec
///   settings are sent back exactly as AO3 has them;
/// - nothing is sent until I press "Save to AO3", after a before-and-after
///   preview;
/// - the bookmark is read first, so a change made elsewhere is shown to me
///   instead of being overwritten.
///
/// The sent tag line is the only part this class builds. Everything else comes
/// from the page it just read.
library;

import '../../models/work.dart';
import '../fetch/page_source.dart';
import '../parse/parsed.dart';
import 'bookmark_edit_page.dart';

/// The one AO3 reader the app uses for changes.
///
/// Start-up sets this to the same reader that sync and downloads use. Then a
/// tag save waits its turn behind a sync, and the whole app still makes one
/// request at a time, at least 5 seconds apart. When it is null the tag screen
/// says so instead of making a second reader with its own queue.
class Ao3WriteSource {
  const Ao3WriteSource._();

  static Ao3PageSource? shared;
}

/// Where a bookmark's edit form lives.
Uri bookmarkEditAddress(String bookmarkId) {
  return Uri.parse(
    'https://archiveofourown.org/bookmarks/${Uri.encodeComponent(bookmarkId)}/edit',
  );
}

/// Two tag lines are the same when the names match, in the same order, with
/// capital letters and spaces ignored.
bool sameTagNames(List<String> a, List<String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (int i = 0; i < a.length; i++) {
    final String left = a[i].trim().toLowerCase();
    final String right = b[i].trim().toLowerCase();
    if (left != right) {
      return false;
    }
  }
  return true;
}

/// One bookmark, read from AO3, ready to be shown and then saved.
class BookmarkEditPreview {
  const BookmarkEditPreview({
    required this.work,
    required this.wantedTags,
    required this.onAo3Tags,
    required this.inAppTags,
    required this.address,
    required this.page,
  });

  final Work work;

  /// The tags I want.
  final List<String> wantedTags;

  /// The tags AO3 has right now.
  final List<String> onAo3Tags;

  /// The tags the app had saved before this screen opened.
  final List<String> inAppTags;

  final Uri address;
  final BookmarkEditPage page;

  /// True when AO3's tags and the app's copy disagree, which happens when the
  /// bookmark was changed on another device or in a browser.
  bool get hasConflict => !sameTagNames(onAo3Tags, inAppTags);

  /// True when there is nothing to send.
  bool get isUnchanged => sameTagNames(onAo3Tags, wantedTags);
}

/// Reads a bookmark's tags and saves a new tag line.
class BookmarkTagWriter {
  BookmarkTagWriter({required Ao3PageSource source}) : _source = source;

  final Ao3PageSource _source;

  /// The same reader, when it can send the one allowed form. A reader that only
  /// reads gives null, and a save says so instead of pretending.
  Ao3FormPoster? get _poster =>
      _source is Ao3FormPoster ? _source as Ao3FormPoster : null;

  /// Reads the bookmark's edit form and works out what would change.
  ///
  /// No change is made by this call: it is one read, through the same queue as
  /// every other AO3 request.
  Future<BookmarkEditPreview> prepare(
    Work work, {
    required List<String> wantedTags,
  }) async {
    final String? bookmarkId = work.bookmarkId;
    if (bookmarkId == null || bookmarkId.trim().isEmpty) {
      throw const Ao3ParseException(
        'This work has no AO3 bookmark, so its tags cannot be changed here.',
      );
    }
    // The read uses the edit page. The change goes to the address the form
    // itself names, because that is what AO3 expects a browser to use.
    final Uri readAddress = bookmarkEditAddress(bookmarkId);
    final String html = await _source.page(readAddress);
    final BookmarkEditPage page =
        parseBookmarkEditPage(html, address: readAddress);
    return BookmarkEditPreview(
      work: work,
      wantedTags: List<String>.unmodifiable(wantedTags),
      onAo3Tags: page.tags,
      inAppTags: work.bookmarkTags
          .map((dynamic tag) => tag.name as String)
          .toList(growable: false),
      address: Uri.parse(page.action),
      page: page,
    );
  }

  /// Sends the new tag line.
  ///
  /// Every other field goes back exactly as the page had it: notes,
  /// collections, private and rec. Nothing else is sent, and no bookmark is
  /// ever deleted or recreated.
  Future<void> save(BookmarkEditPreview preview) async {
    final Ao3FormPoster? poster = _poster;
    if (poster == null) {
      throw const Ao3NetworkError(
        'This AO3 reader cannot send changes to AO3, so nothing was saved.',
      );
    }
    final BookmarkEditPage page = preview.page;
    final Map<String, String> fields = <String, String>{
      if (page.methodOverride != null) '_method': page.methodOverride!,
      'authenticity_token': page.authenticityToken,
      'bookmark[tag_string]': joinTagString(preview.wantedTags),
      'bookmark[bookmarker_notes]': page.notes,
      // An unchecked box is left out, which is how a form says "false".
      if (page.isPrivate) 'bookmark[private]': '1',
      if (page.isRec) 'bookmark[rec]': '1',
    };
    final String? collections = page.collections;
    if (collections != null) {
      fields['bookmark[collection_names]'] = collections;
    }
    await poster.postForm(preview.address, fields);
  }
}
