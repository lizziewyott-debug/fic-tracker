/// The reader: one story, with chapters, search, marks and my place kept.
///
/// The story file is only read. Nothing in it can run: the reader draws text and
/// nothing else, so a script in an HTML file or an image in an EPUB does
/// nothing here.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/db/dao/work_dao.dart';
import '../../core/downloads/download_models.dart';
import '../../core/models/enums.dart';
import '../../core/models/work.dart';
import '../../core/reader/book.dart';
import '../../core/reader/reader_controller.dart';
import '../../core/reader/reader_fonts.dart';
import '../../core/reader/reader_pager.dart';
import '../../core/reader/reader_settings.dart';
import '../../core/reader/reader_store.dart';
import 'dictionary_sheet.dart';
import 'quotes_screen.dart';
import 'reader_details_panel.dart';
import 'reader_settings_sheet.dart';
import 'reader_text.dart';

/// The question the reader asks at the end of a fic.
///
/// It always asks, and it never marks anything by itself. It is public so a
/// test can show the question without a whole story file.
Future<bool?> askMarkFicRead(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Last chapter. Mark this fic as Read?'),
      content: const Text(
        'You are at the end. Fic Tracker never changes your status without '
        'asking. Mark it Read now?',
      ),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('reader-mark-read-not-now'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          key: const ValueKey<String>('reader-mark-read'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Mark as Read'),
        ),
      ],
    ),
  );
}

/// Puts every value back after "Mark as Read", for the Undo button.
Future<void> undoMarkFicRead({
  required WorkDao works,
  required Work before,
}) async {
  final int? id = before.id;
  if (id == null) {
    return;
  }
  await works.setReadingStatus(id, before.readingStatus);
  await works.updateFields(id, <String, Object?>{
    'date_finished': before.dateFinished?.millisecondsSinceEpoch,
    'current_chapter': before.currentChapter,
  });
}

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.workId});

  final int workId;

  static Future<void> open(BuildContext context, int workId) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => ReaderScreen(workId: workId),
      ),
    );
  }

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final PageController _pager = PageController();
  final FocusNode _keyboard = FocusNode(debugLabel: 'reader');
  final ScrollController _scroll = ScrollController();

  ReaderController? _controller;
  bool _started = false;
  bool _askedAboutRead = false;
  bool _missing = false;
  String? _selected;
  Timer? _saveTimer;

  /// Where the reading ruler is while I drag it. Null when I am not dragging.
  double? _rulerDrag;
  ReaderFlow _shownFlow = ReaderFlow.scroll;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    final AppScope scope = AppScope.of(context);
    final ReaderController controller = ReaderController(
      work: const Work(title: 'Loading'),
      downloads: scope.downloads,
      store: scope.readerStore,
      workDao: scope.workDao,
      settings: scope.settingsDao,
    );
    _controller = controller;
    _load(controller);
  }

  Future<void> _load(ReaderController controller) async {
    final Work? work;
    try {
      work = await AppScope.of(context).workDao.findById(widget.workId);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('The library could not be read: $error')),
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (work == null) {
      setState(() => _missing = true);
      return;
    }
    controller.work = work;
    await controller.open();
    if (!mounted) {
      return;
    }
    _shownFlow = controller.settings.flow;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpToStart(controller);
    });
  }

  void _jumpToStart(ReaderController controller) {
    if (controller.settings.flow == ReaderFlow.pages) {
      if (!_pager.hasClients) {
        return;
      }
      if (controller.pageIndex > 0) {
        _pager.jumpToPage(controller.pageIndex);
      }
      return;
    }
    // One chapter at a time: the chapter is a page, and the place inside it is
    // a scroll offset. The offset is restored even when no page view is built.
    if (_pager.hasClients && controller.chapterIndex > 0) {
      _pager.jumpToPage(controller.chapterIndex);
    }
    final double offset = controller.startOffset;
    if (offset > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(offset.clamp(0, _scroll.position.maxScrollExtent));
        }
      });
    }
  }

  @override
  void dispose() {
    // A scroll a moment before leaving still saves my place: the save waits
    // 400 ms, and leaving must not throw those few lines away.
    if (_saveTimer?.isActive ?? false) {
      _saveTimer?.cancel();
      final ReaderController? controller = _controller;
      if (controller != null && _scroll.hasClients) {
        unawaited(controller.saveScrollPlace(_scroll.offset));
      }
    }
    _saveTimer?.cancel();
    _pager.dispose();
    _scroll.dispose();
    _keyboard.dispose();
    _controller?.dispose();
    super.dispose();
  }

  ReaderController? get _reader => _controller;

  // ------------------------------------------------------------------ moving

  Future<void> _turn(int delta) async {
    final ReaderController? controller = _reader;
    if (controller == null || controller.loading) {
      return;
    }
    if (_shownFlow == ReaderFlow.pages) {
      if (!_pager.hasClients) {
        return;
      }
      final int target =
          (controller.pageIndex + delta).clamp(0, controller.pages.length - 1);
      await _pager.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
      return;
    }
    final int chapters = controller.book?.chapters.length ?? 0;
    final int next = (controller.chapterIndex + delta).clamp(0, chapters - 1);
    if (next == controller.chapterIndex) {
      return;
    }
    await _goToChapter(next);
  }

  Future<void> _onPageChanged(int index) async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    await controller.goToPage(index);
    if (!mounted) {
      return;
    }
    _maybeAskAboutRead(controller);
  }

  void _maybeAskAboutRead(ReaderController controller, {bool? atEnd}) {
    if (_askedAboutRead || !(atEnd ?? controller.atEnd)) {
      return;
    }
    if (controller.work.readingStatus == ReadingStatus.read) {
      return;
    }
    _askedAboutRead = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      final bool? yes = await askMarkFicRead(context);
      if (yes != true || !mounted) {
        return;
      }
      // Kept before the change, so Undo can put every value back.
      final AppScope scope = AppScope.of(context);
      final Work before = controller.work;
      await controller.markRead();
      if (!mounted) {
        return;
      }
      setState(() {});
      await _showKudosReminder(controller);
      if (!mounted) {
        return;
      }
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        content: const Text('Marked this fic as Read.'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await undoMarkFicRead(works: scope.workDao, before: before);
            final int? id = before.id;
            if (id != null) {
              final Work? again = await scope.workDao.findById(id);
              if (again != null && mounted) {
                controller.work = again;
                setState(() {});
              }
            }
          },
        ),
      ));
    });
  }

  Future<void> _showKudosReminder(ReaderController controller) async {
    final String link = controller.work.workUrl ?? '';
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Marked as Read'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'You finished this story. If you enjoyed it, this is a good '
              'moment to leave kudos or a comment on AO3.',
            ),
            if (link.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              SelectableText(link,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            const Text(
              'Fic Tracker never posts anything to AO3 for you.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: <Widget>[
          if (link.isNotEmpty)
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content:
                          Text('AO3 link copied. Paste it in your browser.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.copy_all_outlined, size: 18),
              label: const Text('Copy AO3 link'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _onScrollNotification(ScrollNotification notification) {
    if (notification is! ScrollEndNotification) {
      return;
    }
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    final int chapters = controller.book?.chapters.length ?? 0;
    final bool atBottom = _scroll.hasClients &&
        _scroll.position.extentAfter < 24 &&
        controller.chapterIndex >= chapters - 1;
    if (atBottom) {
      _maybeAskAboutRead(controller, atEnd: true);
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      if (_scroll.hasClients) {
        controller.saveScrollPlace(_scroll.offset);
      }
    });
  }

  // ------------------------------------------------------------------- marks

  Future<void> _addBookmark() async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    final ReaderMark? mark = await controller.addBookmark();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mark == null
            ? 'A bookmark needs a page to sit on.'
            : 'Bookmark added to this chapter.'),
      ),
    );
  }

  /// Looks up the selected word in the dictionary on this device.
  Future<void> _lookUpSelection() async {
    final String? text = _selected;
    if (text == null || text.trim().isEmpty) {
      return;
    }
    await showDictionarySheet(context, text);
  }

  Future<void> _highlightSelection() async {
    final ReaderController? controller = _reader;
    final String? text = _selected;
    if (controller == null || text == null || text.trim().isEmpty) {
      return;
    }
    final TextEditingController note = TextEditingController();
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Highlight this text'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              text.trim(),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                helperText:
                    'A note makes this a quote, kept in your quote list.',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('reader-save-highlight'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final String noteText = note.text;
    note.dispose();
    if (save != true || !mounted) {
      return;
    }
    final ReaderMark? mark =
        await controller.addHighlight(text, note: noteText);
    if (!mounted) {
      return;
    }
    setState(() => _selected = null);
    if (mark == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The selected text was not found in this story, so it was not saved.',
          ),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Highlight saved in this story.')),
    );
  }

  Future<void> _openContents() async {
    final ReaderController? controller = _reader;
    final BookDocument? book = controller?.book;
    if (controller == null || book == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (BuildContext context, ScrollController scroll) {
            return ListView.builder(
              controller: scroll,
              itemCount: book.chapters.length + 1,
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return const ListTile(
                    title: Text('Contents'),
                    subtitle: Text('Tap a chapter to go there.'),
                  );
                }
                final int chapterIndex = index - 1;
                final BookChapter chapter = book.chapters[chapterIndex];
                final bool current = chapterIndex == controller.chapterIndex;
                return ListTile(
                  selected: current,
                  leading: Text('${chapterIndex + 1}'),
                  title: Text(chapter.title),
                  subtitle: Text(
                    '${chapter.wordCount} words',
                  ),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await _goToChapter(chapterIndex);
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _goToChapter(int chapterIndex) async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    await _jumpToPlace(
      ReaderPager.pageForPlace(controller.pages, chapterIndex, 0),
    );
  }

  /// Jumps to a page, or to a chapter when the reader scrolls by chapter.
  Future<void> _jumpToPlace(int page) async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    await controller.goToPage(page);
    if (!mounted) {
      return;
    }
    if (_shownFlow == ReaderFlow.pages) {
      if (_pager.hasClients) {
        _pager.jumpToPage(page);
      }
    } else if (_scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    _maybeAskAboutRead(controller);
  }

  Future<void> _openSearch() async {
    final ReaderController? controller = _reader;
    final BookDocument? book = controller?.book;
    if (controller == null || book == null) {
      return;
    }
    final TextEditingController query = TextEditingController();
    List<BookSearchHit> hits = const <BookSearchHit>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.7,
                child: Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: TextField(
                        controller: query,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Find in this story',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (String value) {
                          setSheetState(() => hits = book.search(value));
                        },
                      ),
                    ),
                    Expanded(
                      child: hits.isEmpty
                          ? Center(
                              child: Text(
                                query.text.trim().isEmpty
                                    ? 'Type a word or phrase.'
                                    : 'No match in this story.',
                              ),
                            )
                          : ListView.builder(
                              itemCount: hits.length,
                              itemBuilder: (BuildContext context, int index) {
                                final BookSearchHit hit = hits[index];
                                return ListTile(
                                  title: Text(
                                    hit.snippet,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                  subtitle: Text(hit.chapterTitle),
                                  onTap: () async {
                                    Navigator.of(context).pop();
                                    final int page = ReaderPager.pageForPlace(
                                      controller.pages,
                                      hit.place.chapterIndex,
                                      hit.place.paragraphIndex,
                                    );
                                    await _jumpToPlace(page);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    query.dispose();
  }

  Future<void> _openMarks() async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) {
        final List<ReaderMark> marks = controller.marks;
        final List<ReaderMark> bookmarks =
            marks.where((ReaderMark m) => m.kind == MarkKind.bookmark).toList();
        final List<ReaderMark> highlights = marks
            .where((ReaderMark m) => m.kind == MarkKind.highlight)
            .toList();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          builder: (BuildContext context, ScrollController scroll) {
            return ListView(
              controller: scroll,
              children: <Widget>[
                ListTile(
                  title: const Text('My marks in this story'),
                  subtitle: Text(
                    '${bookmarks.length} bookmark${bookmarks.length == 1 ? '' : 's'}, '
                    '${highlights.length} highlight${highlights.length == 1 ? '' : 's'}',
                  ),
                  trailing: TextButton(
                    onPressed: () {
                      final NavigatorState navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (BuildContext context) =>
                              const QuotesScreen(),
                        ),
                      );
                    },
                    child: const Text('All quotes'),
                  ),
                ),
                const Divider(height: 1),
                for (final ReaderMark mark in marks)
                  ListTile(
                    leading: Icon(
                      mark.kind == MarkKind.bookmark
                          ? Icons.bookmark_outline
                          : Icons.format_quote,
                    ),
                    title: Text(
                      mark.text.isEmpty
                          ? 'Chapter ${mark.chapterIndex + 1}'
                          : mark.text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      <String>[
                        'Chapter ${mark.chapterIndex + 1}',
                        if ((mark.note ?? '').trim().isNotEmpty) mark.note!,
                      ].join(' · '),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (String action) async {
                        if (action == 'note') {
                          final TextEditingController note =
                              TextEditingController(text: mark.note ?? '');
                          final bool? save = await showDialog<bool>(
                            context: context,
                            builder: (BuildContext context) => AlertDialog(
                              title: const Text('Note for this quote'),
                              content: TextField(
                                controller: note,
                                maxLines: 4,
                                decoration: const InputDecoration(
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              actions: <Widget>[
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(true),
                                  child: const Text('Save'),
                                ),
                              ],
                            ),
                          );
                          final String value = note.text;
                          note.dispose();
                          if (save == true) {
                            await controller.setNote(mark, value);
                            if (context.mounted) {
                              Navigator.of(context).pop();
                              await _openMarks();
                            }
                          }
                        } else if (action == 'delete') {
                          final bool? yes = await showDialog<bool>(
                            context: context,
                            builder: (BuildContext context) => AlertDialog(
                              title: const Text('Remove this mark?'),
                              content: const Text(
                                'This removes your bookmark or highlight from '
                                'this story. The story itself is not changed, '
                                'and nothing goes to AO3.',
                              ),
                              actions: <Widget>[
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(false),
                                  child: const Text('Keep it'),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(true),
                                  child: const Text('Remove'),
                                ),
                              ],
                            ),
                          );
                          if (yes == true) {
                            await controller.deleteMark(mark);
                            if (context.mounted) {
                              Navigator.of(context).pop();
                              await _openMarks();
                            }
                          }
                        } else {
                          Navigator.of(context).pop();
                          final bool found = await controller.goToMark(mark);
                          if (found && mounted) {
                            await _jumpToPlace(controller.pageIndex);
                          }
                        }
                      },
                      itemBuilder: (BuildContext context) =>
                          const <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'note',
                          child: Text('Add or change a note'),
                        ),
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Text('Remove this mark'),
                        ),
                      ],
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await controller.goToMark(mark);
                      if (mounted) {
                        await _jumpToPlace(controller.pageIndex);
                      }
                    },
                  ),
                if (marks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No marks yet. Use the bookmark button for a place, or '
                      'select words to highlight them.',
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  /// A small panel with the work's tags, so a tag can be tapped here too.
  Future<void> _openDetails() {
    return ReaderDetailsPanel.open(context, workId: widget.workId);
  }

  Future<void> _openSettings() async {
    final ReaderController? controller = _reader;
    if (controller == null) {
      return;
    }
    final ReaderSettings? next = await showReaderSettingsSheet(
      context,
      controller.settings,
    );
    if (next == null || !mounted) {
      return;
    }
    await controller.updateSettings(next);
    if (!mounted) {
      return;
    }
    if (next.flow != _shownFlow) {
      setState(() => _shownFlow = next.flow);
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _jumpToStart(controller));
    }
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    if (_missing) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('This story is not in your library any more.'),
          ),
        ),
      );
    }
    final ReaderController? controller = _reader;
    if (controller == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? child) {
        final _ReaderColours colours =
            _ReaderColours.of(context, controller.settings);
        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _turn(1),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _turn(-1),
            const SingleActivator(LogicalKeyboardKey.pageDown): () => _turn(1),
            const SingleActivator(LogicalKeyboardKey.pageUp): () => _turn(-1),
            const SingleActivator(LogicalKeyboardKey.escape): () {
              Navigator.of(context).maybePop();
            },
            const SingleActivator(LogicalKeyboardKey.keyB): _addBookmark,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                _openSearch,
          },
          child: Focus(
            focusNode: _keyboard,
            autofocus: true,
            child: Scaffold(
              backgroundColor: colours.background,
              appBar: _appBar(context, controller, colours),
              body: _body(context, controller, colours),
              bottomNavigationBar: _bottomBar(context, controller, colours),
              floatingActionButton:
                  _selected == null || _selected!.trim().isEmpty
                      ? null
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            FloatingActionButton.small(
                              key: const ValueKey<String>('reader-look-up'),
                              tooltip: 'Look up a word',
                              heroTag: 'reader-look-up',
                              onPressed: _lookUpSelection,
                              child: const Icon(Icons.menu_book_outlined),
                            ),
                            const SizedBox(height: 8),
                            FloatingActionButton.extended(
                              key: const ValueKey<String>('reader-highlight'),
                              heroTag: 'reader-highlight',
                              onPressed: _highlightSelection,
                              icon: const Icon(Icons.border_color),
                              label: const Text('Highlight'),
                            ),
                          ],
                        ),
            ),
          ),
        );
      },
    );
  }

  AppBar _appBar(
    BuildContext context,
    ReaderController controller,
    _ReaderColours colours,
  ) {
    final Work work = controller.work;
    final BookChapter? chapter = controller.chapter;
    final int chapterCount = controller.book?.chapters.length ?? 0;
    return AppBar(
      backgroundColor: colours.panel,
      foregroundColor: colours.text,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            work.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          if (chapter != null)
            Text(
              '${chapter.title} · chapter ${controller.chapterIndex + 1} of $chapterCount',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: colours.muted),
            ),
        ],
      ),
      actions: _appBarActions(context),
    );
  }

  /// A wide window shows every button. A phone keeps the search button and
  /// puts the rest behind one menu.
  List<Widget> _appBarActions(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 600;
    if (wide) {
      return <Widget>[
        IconButton(
          key: const ValueKey<String>('reader-details'),
          tooltip: 'Details and tags',
          icon: const Icon(Icons.sell_outlined),
          onPressed: _openDetails,
        ),
        IconButton(
          tooltip: 'Contents',
          icon: const Icon(Icons.list_alt),
          onPressed: _openContents,
        ),
        IconButton(
          tooltip: 'Find in this story',
          icon: const Icon(Icons.search),
          onPressed: _openSearch,
        ),
        IconButton(
          tooltip: 'Bookmark this place',
          icon: const Icon(Icons.bookmark_add_outlined),
          onPressed: _addBookmark,
        ),
        IconButton(
          tooltip: 'My marks',
          icon: const Icon(Icons.auto_stories_outlined),
          onPressed: _openMarks,
        ),
        IconButton(
          tooltip: 'Reading settings',
          icon: const Icon(Icons.tune),
          onPressed: _openSettings,
        ),
      ];
    }
    return <Widget>[
      IconButton(
        key: const ValueKey<String>('reader-details'),
        tooltip: 'Details and tags',
        icon: const Icon(Icons.sell_outlined),
        onPressed: _openDetails,
      ),
      IconButton(
        tooltip: 'Find in this story',
        icon: const Icon(Icons.search),
        onPressed: _openSearch,
      ),
      PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (String value) {
          switch (value) {
            case 'details':
              _openDetails();
            case 'contents':
              _openContents();
            case 'bookmark':
              _addBookmark();
            case 'marks':
              _openMarks();
            case 'settings':
              _openSettings();
          }
        },
        itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
          PopupMenuItem<String>(
            value: 'details',
            child: Text('Details and tags'),
          ),
          PopupMenuItem<String>(value: 'contents', child: Text('Contents')),
          PopupMenuItem<String>(
            value: 'bookmark',
            child: Text('Bookmark this place'),
          ),
          PopupMenuItem<String>(value: 'marks', child: Text('My marks')),
          PopupMenuItem<String>(
            value: 'settings',
            child: Text('Reading settings'),
          ),
        ],
      ),
    ];
  }

  Widget _body(
    BuildContext context,
    ReaderController controller,
    _ReaderColours colours,
  ) {
    if (controller.loading) {
      return Center(child: CircularProgressIndicator(color: colours.accent));
    }
    final BookOpenException? problem = controller.problem;
    if (problem != null) {
      return _ProblemView(
        problem: problem,
        work: controller.work,
        colours: colours,
        onDownload: () => _downloadMissing(controller),
      );
    }
    final BookDocument? book = controller.book;
    if (book == null || controller.pages.isEmpty) {
      return Center(
        child: Text('This story has no readable text.',
            style: TextStyle(color: colours.text)),
      );
    }

    final Widget content;
    if (_shownFlow == ReaderFlow.pages) {
      content = PageView.builder(
        controller: _pager,
        itemCount: controller.pages.length,
        onPageChanged: _onPageChanged,
        itemBuilder: (BuildContext context, int index) {
          final ReaderPage page = controller.pages[index];
          return _pageView(context, controller, colours, page);
        },
      );
    } else {
      // Scroll mode: the whole chapter moves under my eyes, and a swipe moves
      // to the next or the last chapter.
      content = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (DragEndDetails details) {
          final double speed = details.primaryVelocity ?? 0;
          if (speed < -180) {
            _turn(1);
          } else if (speed > 180) {
            _turn(-1);
          }
        },
        child: _chapterScroll(
          context,
          controller,
          colours,
          controller.chapterIndex.clamp(0, book.chapters.length - 1),
        ),
      );
    }

    return Stack(
      children: <Widget>[
        content,
        if (controller.settings.rulerOn)
          Positioned(
            left: 0,
            right: 0,
            // While I drag, the line follows my finger in memory only. The
            // setting is written once, when the drag ends.
            top: MediaQuery.sizeOf(context).height *
                (_rulerDrag ?? controller.settings.rulerAt),
            child: GestureDetector(
              onVerticalDragUpdate: (DragUpdateDetails details) {
                final double height = MediaQuery.sizeOf(context).height;
                final double from = _rulerDrag ?? controller.settings.rulerAt;
                setState(() {
                  _rulerDrag =
                      (from + (details.delta.dy / height)).clamp(0.0, 0.92);
                });
              },
              onVerticalDragEnd: (DragEndDetails details) {
                final double? at = _rulerDrag;
                if (at == null) {
                  return;
                }
                unawaited(controller.updateSettings(
                  controller.settings.copyWith(rulerAt: at),
                ));
                setState(() => _rulerDrag = null);
              },
              onVerticalDragCancel: () {
                setState(() => _rulerDrag = null);
              },
              child: Container(
                height: 56,
                decoration: BoxDecoration(
                  color: colours.text.withValues(alpha: 0.08),
                  border: Border(
                    top: BorderSide(
                        color: colours.accent.withValues(alpha: 0.5)),
                    bottom: BorderSide(
                        color: colours.accent.withValues(alpha: 0.5)),
                  ),
                ),
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.drag_handle,
                    size: 18,
                    color: colours.muted,
                    semanticLabel: 'Reading ruler. Drag up or down.',
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// One page of a story, with the ruler and my highlights drawn in.
  Widget _pageView(
    BuildContext context,
    ReaderController controller,
    _ReaderColours colours,
    ReaderPage page,
  ) {
    final ReaderSettings settings = controller.settings;
    return SelectionArea(
      onSelectionChanged: (SelectedContent? content) {
        final String? text = content?.plainText;
        if (text != _selected) {
          setState(() => _selected = text);
        }
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(settings.margin, 18, settings.margin, 40),
        children: <Widget>[
          if (page.pageInChapter == 1) ...<Widget>[
            Text(
              page.chapterTitle,
              style: _style(settings, colours, BookBlockStyle.heading1),
            ),
            if (controller.book?.note != null)
              _fileNote(controller.book!.note!, colours),
            const SizedBox(height: 14),
          ],
          for (int i = 0; i < page.blocks.length; i++)
            _blockWidget(
              controller,
              colours,
              page.blocks[i],
              page.chapterIndex,
              page.startParagraph + i,
            ),
        ],
      ),
    );
  }

  Widget _chapterScroll(
    BuildContext context,
    ReaderController controller,
    _ReaderColours colours,
    int chapterIndex,
  ) {
    final BookDocument book = controller.book!;
    final BookChapter chapter = book.chapters[chapterIndex];
    final ReaderSettings settings = controller.settings;
    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification notification) {
        _onScrollNotification(notification);
        return false;
      },
      child: SelectionArea(
        onSelectionChanged: (SelectedContent? content) {
          final String? text = content?.plainText;
          if (text != _selected) {
            setState(() => _selected = text);
          }
        },
        child: ListView.builder(
          controller: _scroll,
          padding:
              EdgeInsets.fromLTRB(settings.margin, 18, settings.margin, 48),
          itemCount: chapter.blocks.length + 1,
          itemBuilder: (BuildContext context, int index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      chapter.title,
                      style: _style(settings, colours, BookBlockStyle.heading1),
                    ),
                    if (controller.book?.note != null)
                      _fileNote(controller.book!.note!, colours),
                  ],
                ),
              );
            }
            return _blockWidget(
              controller,
              colours,
              chapter.blocks[index - 1],
              chapterIndex,
              index - 1,
            );
          },
        ),
      ),
    );
  }

  /// A plain line about this copy, for example "PDF: text only".
  Widget _fileNote(String note, _ReaderColours colours) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline, size: 15, color: colours.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              note,
              style: TextStyle(fontSize: 12, color: colours.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _blockWidget(
    ReaderController controller,
    _ReaderColours colours,
    BookBlock block,
    int chapterIndex,
    int paragraphIndex,
  ) {
    final ReaderSettings settings = controller.settings;
    if (block.style == BookBlockStyle.divider) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Divider(color: colours.muted.withValues(alpha: 0.4)),
      );
    }
    final TextStyle style = _style(settings, colours, block.style);
    final List<ReaderMark> marks =
        controller.marksIn(chapterIndex, paragraphIndex);
    final TextSpan span = buildBlockSpan(
      block: block,
      marks: marks,
      style: style,
      highlight: colours.accent.withValues(alpha: 0.28),
      highlightText: colours.text,
    );
    final double gap = switch (block.style) {
      BookBlockStyle.heading1 => 16,
      BookBlockStyle.heading2 => 12,
      BookBlockStyle.listItem => 4,
      _ => 10,
    };
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: Text.rich(span, textAlign: TextAlign.left),
    );
  }

  TextStyle _style(
    ReaderSettings settings,
    _ReaderColours colours,
    BookBlockStyle block,
  ) {
    final String? family = ReaderFonts.family(settings.font);
    final List<String> fallback = ReaderFonts.fallback(settings.font);
    final double size = switch (block) {
      BookBlockStyle.heading1 => settings.fontSize * 1.45,
      BookBlockStyle.heading2 => settings.fontSize * 1.2,
      BookBlockStyle.listItem => settings.fontSize * 0.97,
      BookBlockStyle.quote => settings.fontSize,
      _ => settings.fontSize,
    };
    return TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: size,
      height: settings.lineHeight,
      letterSpacing: ReaderFonts.letterSpacing(settings.font),
      wordSpacing: ReaderFonts.wordSpacing(settings.font),
      color: colours.text,
      fontWeight:
          block == BookBlockStyle.heading1 || block == BookBlockStyle.heading2
              ? FontWeight.w700
              : FontWeight.w400,
      fontStyle:
          block == BookBlockStyle.quote ? FontStyle.italic : FontStyle.normal,
    );
  }

  Widget _bottomBar(
    BuildContext context,
    ReaderController controller,
    _ReaderColours colours,
  ) {
    final bool open = controller.isOpen;
    final String place = controller.pages.isEmpty
        ? ''
        : _shownFlow == ReaderFlow.pages
            ? 'Page ${controller.pageIndex + 1} of ${controller.pages.length}'
            : 'Chapter ${controller.chapterIndex + 1} of '
                '${controller.book?.chapters.length ?? 0}';
    return Container(
      color: colours.panel,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LinearProgressIndicator(
              value: controller.fraction,
              minHeight: 3,
              backgroundColor: colours.muted.withValues(alpha: 0.2),
              color: colours.accent,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Row(
                children: <Widget>[
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: open ? () => _turn(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          place,
                          style: TextStyle(fontSize: 12, color: colours.text),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          open ? controller.timeLeft : '',
                          style: TextStyle(fontSize: 11, color: colours.muted),
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: open ? () => _turn(1) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadMissing(ReaderController controller) async {
    final AppScope scope = AppScope.of(context);
    final Work work = controller.work;
    final DownloadFormat format = scope.downloads.settings.formats.isEmpty
        ? DownloadFormat.epub
        : scope.downloads.settings.formats.first;
    // A file that will not open is still "current", so ask for a new copy.
    final DownloadResult result =
        await scope.downloads.downloadOne(work, format, skipCurrent: false);
    if (!mounted) {
      return;
    }
    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error ?? 'The download did not work.')),
      );
      return;
    }
    await controller.open();
    if (!mounted) {
      return;
    }
    _jumpToStart(controller);
  }
}

/// The colours the reader draws with: my theme, or sepia, or high contrast.
class _ReaderColours {
  const _ReaderColours({
    required this.background,
    required this.panel,
    required this.text,
    required this.muted,
    required this.accent,
  });

  final Color background;
  final Color panel;
  final Color text;
  final Color muted;
  final Color accent;

  static _ReaderColours of(BuildContext context, ReaderSettings settings) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    if (settings.highContrast) {
      return _ReaderColours(
        background: dark ? Colors.black : Colors.white,
        panel: dark ? const Color(0xFF111111) : const Color(0xFFF2F2F2),
        text: dark ? Colors.white : Colors.black,
        muted: dark ? const Color(0xFFDDDDDD) : const Color(0xFF333333),
        accent: dark ? const Color(0xFFFFD24A) : const Color(0xFF6A2C4F),
      );
    }
    if (settings.sepia) {
      return const _ReaderColours(
        background: Color(0xFFF4ECD8),
        panel: Color(0xFFEADFC5),
        text: Color(0xFF3B3226),
        muted: Color(0xFF6B5D49),
        accent: Color(0xFF8A5A2B),
      );
    }
    final ColorScheme scheme = theme.colorScheme;
    return _ReaderColours(
      background: scheme.surface,
      panel: scheme.surfaceContainerHighest,
      text: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      accent: scheme.primary,
    );
  }
}

/// Says why a file would not open, and what to do next.
class _ProblemView extends StatelessWidget {
  const _ProblemView({
    required this.problem,
    required this.work,
    required this.colours,
    required this.onDownload,
  });

  final BookOpenException problem;
  final Work work;
  final _ReaderColours colours;
  final Future<void> Function() onDownload;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.menu_book_outlined, size: 44, color: colours.muted),
              const SizedBox(height: 12),
              Text(
                problem.message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: colours.text),
              ),
              if (problem.suggestion != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  problem.suggestion!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: colours.muted),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('reader-download'),
                    onPressed: () => onDownload(),
                    icon: const Icon(Icons.download),
                    label: const Text('Download from AO3'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Back'),
                  ),
                ],
              ),
              if (work.workUrl != null) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  'You can also read this fic on AO3 in your browser.',
                  style: TextStyle(fontSize: 12, color: colours.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
