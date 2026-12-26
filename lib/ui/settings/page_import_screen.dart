/// Reads my bookmarks one page at a time, from the page I am looking at.
///
/// The browser window shows AO3. The app reads only the page already on screen
/// and imports it with the same parser and merge as a sync. It never loads a
/// bookmarks page by itself, so it still works when automatic loading is
/// blocked. Progress is saved, so I can pause and continue later.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/page_import/page_import_progress.dart';
import '../../core/i18n/strings.dart';
import '../../core/sync/sync_service.dart';
import '../common/ao3_browser_controls.dart';
import 'page_import_browser.dart';

class PageImportScreen extends StatefulWidget {
  const PageImportScreen({
    super.key,
    this.browser,
    this.pollInterval = const Duration(milliseconds: 600),
  });

  /// A test gives a fake, so no real browser is needed.
  final PageImportBrowser? browser;

  /// How often the screen looks at the browser window for a new page.
  final Duration pollInterval;

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const PageImportScreen(),
      ),
    );
  }

  @override
  State<PageImportScreen> createState() => _PageImportScreenState();
}

class _PageImportScreenState extends State<PageImportScreen> {
  late final PageImportBrowser _browser;
  late final bool _ownBrowser;
  PageImportStore? _store;
  PageImportProgress _progress = const PageImportProgress();
  Timer? _poll;
  String? _lastUrl;
  String? _message;
  bool _messageOk = true;
  bool _auto = true;
  bool _busy = false;
  bool _opened = false;
  bool _canBack = false;
  bool _manualPaused = false;
  String? _username;

  @override
  void initState() {
    super.initState();
    _browser = widget.browser ?? createPageImportBrowser();
    _ownBrowser = widget.browser == null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _openBrowser();
    });
    _poll = Timer.periodic(widget.pollInterval, (Timer _) => _look());
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_ownBrowser) {
      _browser.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) {
      return;
    }
    final PageImportStore store =
        PageImportStore(AppScope.of(context).settingsDao);
    final PageImportProgress saved = await store.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _store = store;
      _progress = saved;
    });
  }

  Future<void> _openBrowser() async {
    if (!_browser.supported) {
      setState(() {
        _messageOk = false;
        _message = tr('screen.settings.page.import.this_build_has_no_browser');
      });
      return;
    }
    try {
      // AO3 needs my real user name in the address. The page-by-page import is
      // a fallback, so it still opens the AO3 home page when the name is not
      // known and I can open my bookmarks there myself.
      final SyncService? sync = AppScope.of(context).syncService;
      final String? username =
          await _browser.signedInName() ?? await sync?.signedInUsername();
      _username = username;
      final Uri start = username == null
          ? Uri.parse(Ao3Urls.site)
          : Ao3Urls.bookmarkPage(username, 1);
      await _browser.open(start);
      // The page already on screen is not imported by itself: I press Read this
      // page once. After that, each page I turn to is read automatically.
      final PageSnapshot? first = await _browser.snapshot();
      _lastUrl = first?.url;
      _opened = true;
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _messageOk = false;
        _message = tr(
          'screen.settings.page.import.the_browser_could_not_open_value1',
          <String, String>{'value1': describeProblem(error).message},
        );
      });
    }
  }

  /// Looks at the window. It reads a page only when the address changed and
  /// automatic reading is on.
  Future<void> _look() async {
    if (!mounted) {
      return;
    }
    final bool back = await _browser.canGoBack();
    if (mounted && back != _canBack) {
      setState(() => _canBack = back);
    }
    if (!mounted || _busy || !_auto || !_opened) {
      return;
    }
    final PageSnapshot? page = await _browser.snapshot();
    if (page == null || !page.isBookmarksPage || page.url == _lastUrl) {
      return;
    }
    await _read(page);
  }

  /// Reads the page on screen now.
  Future<void> _read(PageSnapshot page) async {
    if (_busy || !mounted) {
      return;
    }
    if (AppScope.of(context).demoMode) {
      _say(tr('screen.settings.ao3.screen.demo_mode_is_on_so_ao3'), ok: false);
      return;
    }
    final SyncService? sync = AppScope.of(context).syncService;
    if (sync == null) {
      _say(tr('screen.settings.ao3.screen.sync_is_not_switched_on_in'),
          ok: false);
      return;
    }
    setState(() => _busy = true);
    try {
      final int pageNumber = _pageNumber(page.url);
      final PageImportResult result = await sync.importReadBookmarkPage(
        page.html,
        page: pageNumber,
      );
      final PageImportProgress next = PageImportProgress(
        page: pageNumber,
        totalPages: result.totalPages ?? _progress.totalPages,
        imported: _progress.imported + result.added,
        updatedAt: DateTime.now(),
      );
      await _store?.save(next);
      if (!mounted) {
        return;
      }
      setState(() {
        _progress = next;
        _lastUrl = page.url;
      });
      AppScope.of(context).libraryRevision.value++;
      _say(tr(
        'screen.settings.page.import.imported_page_value1_value2_new',
        <String, String>{
          'value1': '$pageNumber',
          'value2': '${result.added}',
          'value3': '${result.seen}',
          'value4': '${result.withTags}',
        },
      ));
    } on Ao3Challenge {
      _pauseAuto();
      _say(tr('screen.settings.page.import.finish_the_check_in_the_window'),
          ok: false);
    } on Ao3Blocked {
      _pauseAuto();
      _say(tr('screen.settings.page.import.ao3_refused_this_page'), ok: false);
    } on Ao3RateLimited {
      _pauseAuto();
      _say(tr('screen.settings.page.import.ao3_asked_to_slow_down'), ok: false);
    } on Ao3NeedsSignIn {
      _pauseAuto();
      _say(tr('screen.settings.page.import.sign_in_to_ao3_in_the_window'),
          ok: false);
    } on Object catch (error) {
      // Do not read the same broken page again on the next timer tick.
      _lastUrl = page.url;
      _say(
        tr('screen.settings.page.import.the_page_could_not_be_imported',
            <String, String>{'value1': describeProblem(error).message}),
        ok: false,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// Stops automatic reading until I press Continue or Read this page.
  void _pauseAuto() {
    if (_auto && mounted) {
      setState(() => _auto = false);
    }
  }

  Future<void> _readButton() async {
    final PageSnapshot? page = await _browser.snapshot();
    if (page == null) {
      _say(tr('screen.settings.page.import.the_browser_is_not_ready'),
          ok: false);
      return;
    }
    if (!page.isBookmarksPage) {
      _say(tr('screen.settings.page.import.open_your_bookmarks_first'),
          ok: false);
      return;
    }
    await _read(page);
  }

  void _toggleAuto() {
    setState(() {
      _auto = !_auto;
      if (_auto) {
        _manualPaused = false;
      }
    });
    if (_auto) {
      // Continue: read the page on screen now, then follow the next turns.
      _readButton();
    } else {
      _say(tr('screen.settings.page.import.paused_your_progress_is_saved'));
    }
  }

  /// A person moved the page by hand. Pause the import and ask first.
  Future<void> _onManualNavigation() async {
    if (!mounted || !_auto) {
      return;
    }
    setState(() {
      _auto = false;
      _manualPaused = true;
    });
  }

  void _keepPaused() {
    setState(() => _manualPaused = false);
  }

  void _continueFromManual() {
    setState(() {
      _manualPaused = false;
      _auto = true;
    });
    _readButton();
  }

  Future<void> _mouseButton(PointerDownEvent event) async {
    if (event.buttons & kBackMouseButton != 0) {
      await _onManualNavigation();
      await _browser.back();
    } else if (event.buttons & kForwardMouseButton != 0) {
      await _onManualNavigation();
      await _browser.forward();
    }
  }

  Future<void> _keyboardBack() async {
    await _onManualNavigation();
    await _browser.back();
  }

  Future<void> _keyboardForward() async {
    await _onManualNavigation();
    await _browser.forward();
  }

  Future<void> _keyboardReload() async {
    await _browser.reload();
  }

  void _say(String text, {bool ok = true}) {
    if (!mounted) {
      return;
    }
    setState(() {
      _message = text;
      _messageOk = ok;
    });
  }

  static int _pageNumber(String url) {
    final Uri? uri = Uri.tryParse(url);
    final int? page = int.tryParse(uri?.queryParameters['page'] ?? '');
    return page == null || page < 1 ? 1 : page;
  }

  String _progressText() {
    final PageImportProgress progress = _progress;
    if (!progress.started) {
      return tr('screen.settings.page.import.nothing_imported_yet');
    }
    final int? total = progress.totalPages;
    if (total == null || total <= 0) {
      return tr('screen.settings.page.import.page_value1_imported',
          <String, String>{'value1': '${progress.page}'});
    }
    return tr(
        'screen.settings.page.import.page_value1_of_value2_imported',
        <String, String>{
          'value1': '${progress.page}',
          'value2': '$total',
        });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Map<ShortcutActivator, VoidCallback> bindings =
        <ShortcutActivator, VoidCallback>{
      if (Platform.isWindows) ...<ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
            _keyboardBack,
        const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true):
            _keyboardForward,
        const SingleActivator(LogicalKeyboardKey.f5): _keyboardReload,
      },
    };
    return PopScope(
      canPop: !_canBack,
      onPopInvokedWithResult: (bool didPop, Object? result) async {
        if (didPop || !_canBack) {
          return;
        }
        await _keyboardBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('screen.settings.page.import.title')),
        ),
        body: SafeArea(
          child: CallbackShortcuts(
            bindings: bindings,
            child: Focus(
              autofocus: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Ao3BrowserToolbar(
                    browser: _browser,
                    username: _username,
                    onManualNavigation: _onManualNavigation,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _progressText(),
                              key: const ValueKey<String>(
                                  'page-import-progress'),
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr('screen.settings.page.import.open_your_bookmarks'),
                              style: theme.textTheme.bodySmall,
                            ),
                            if (_message != null) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                _message!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: _messageOk
                                      ? null
                                      : theme.colorScheme.error,
                                ),
                              ),
                            ],
                            if (_manualPaused) ...<Widget>[
                              const SizedBox(height: 8),
                              Text(
                                'The import is paused because you moved to '
                                'another page. Continue the import?',
                                key: const ValueKey<String>(
                                    'page-import-manual-question'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: <Widget>[
                                  FilledButton(
                                    key: const ValueKey<String>(
                                        'page-import-continue-import'),
                                    onPressed:
                                        _busy ? null : _continueFromManual,
                                    child: const Text('Continue import'),
                                  ),
                                  TextButton(
                                    key: const ValueKey<String>(
                                        'page-import-stay-paused'),
                                    onPressed: _busy ? null : _keepPaused,
                                    child: const Text('Keep paused'),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                FilledButton.icon(
                                  key: const ValueKey<String>(
                                      'page-import-read'),
                                  onPressed: _busy ? null : _readButton,
                                  icon: const Icon(Icons.download, size: 18),
                                  label: Text(tr(
                                      'screen.settings.page.import.read_this_page')),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey<String>(
                                      'page-import-pause'),
                                  onPressed: _busy ? null : _toggleAuto,
                                  icon: Icon(
                                    _auto ? Icons.pause : Icons.play_arrow,
                                    size: 18,
                                  ),
                                  label: Text(_auto
                                      ? tr('screen.settings.page.import.pause')
                                      : tr(
                                          'screen.settings.page.import.continue')),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Listener(
                      onPointerDown: _mouseButton,
                      child: _browser.view(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
