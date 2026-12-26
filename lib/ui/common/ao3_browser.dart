/// One signed-in AO3 browser engine for the whole app, on Windows.
///
/// The engine stays alive while Fic Tracker runs, in a corner of the screen
/// that takes no space. Sign-in, automatic import, the page-by-page import and
/// the browser controls all use this one engine, so the session cookies stay
/// and no second WebView2 controller is made.
///
/// This file must never crash when the browser is missing, for example when
/// the Microsoft WebView2 runtime is not installed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/webview_page_source.dart';
import '../../core/i18n/strings.dart';

class Ao3Browser extends ChangeNotifier
    implements Ao3ShownPageChannel, Ao3BrowserIdentity {
  Ao3Browser._();

  /// The one engine.
  static final Ao3Browser instance = Ao3Browser._();

  static const String site = 'https://archiveofourown.org';
  static const String loginPage = 'https://archiveofourown.org/users/login';

  /// True while a screen shows the engine, so the shell hides its own copy.
  final ValueNotifier<bool> presented = ValueNotifier<bool>(false);

  /// True while a screen shows the engine inside its own layout.
  final ValueNotifier<bool> embedded = ValueNotifier<bool>(false);

  /// Set when a link to a website outside AO3 was clicked.
  final ValueNotifier<String?> externalRequest = ValueNotifier<String?>(null);

  WebviewController? _controller;
  bool _initialized = false;
  bool _loading = false;
  bool _atAo3 = false;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _blockingExternal = false;
  String? _reason;
  String _currentUrl = '';
  Future<void>? _starting;
  StreamSubscription<LoadingState>? _stateSubscription;
  StreamSubscription<String>? _urlSubscription;
  StreamSubscription<HistoryChanged>? _historySubscription;

  /// True on the only platform this file is for.
  static bool get supported => Platform.isWindows;

  /// Why the engine is not usable, in plain words. Null when it is fine.
  String? get unavailableReason => _reason;

  /// True when the engine has an AO3 page. A blank area means it has none.
  bool get showsPage =>
      supported && _initialized && _reason == null && _currentUrl.isNotEmpty;

  /// The page the engine is on right now.
  String get currentUrl => _currentUrl;

  bool get canGoBack => _canGoBack;

  bool get canGoForward => _canGoForward;

  bool get isLoading => _loading;

  /// The WebView2 runtime version, or null when it is not installed.
  static Future<String?> runtimeVersion() async {
    if (!supported) {
      return null;
    }
    try {
      return await WebviewController.getWebViewVersion();
    } on Object {
      return null;
    }
  }

  /// Makes the engine full size, because a person must finish a check.
  Future<bool> show() async {
    if (!supported) {
      return false;
    }
    embedded.value = false;
    presented.value = true;
    final bool started = await ensureStarted();
    if (started) {
      return true;
    }
    presented.value = false;
    return false;
  }

  /// Loads one AO3 page in the signed-in browser and waits for it.
  @override
  Future<bool> openPage(Uri uri) async {
    if (!supported || !Ao3Urls.isAo3Url(uri.toString())) {
      return false;
    }
    final bool started = await ensureStarted();
    if (!started) {
      return false;
    }
    return _goTo(uri.toString());
  }

  /// Makes the current page visible for a person.
  @override
  Future<void> present() async {
    if (supported) {
      embedded.value = false;
      presented.value = true;
      notifyListeners();
    }
  }

  /// Puts the engine back in its small corner.
  void hide() {
    presented.value = false;
  }

  /// Puts the tiny browser in the widget tree. The app shell calls this once.
  Widget buildHost() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _Ao3BrowserHost(browser: this);
  }

  /// Shows the engine inside a screen, for example the page-by-page import.
  Widget buildEmbeddedView() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _Ao3EmbeddedHost(browser: this);
  }

  /// Starts the engine and leaves it on AO3, ready to read pages.
  @override
  Future<bool> ensureStarted() async {
    if (!supported) {
      _reason ??= tr('screen.common.ao3.browser.the_built_in_browser_is_used');
      return false;
    }
    await _attach();
    if (!_initialized || _reason != null) {
      return false;
    }
    if (!_atAo3 && _currentUrl.isEmpty) {
      await _goTo(site);
    }
    return _atAo3;
  }

  /// Opens AO3's own sign-in page and waits for it to finish loading.
  Future<bool> openLogin() async {
    final bool started = await ensureStarted();
    if (!started) {
      return false;
    }
    return _goTo(loginPage);
  }

  /// Goes back one page in the browser history.
  Future<void> back() async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized || !_canGoBack) {
      return;
    }
    try {
      await controller.goBack();
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
    }
  }

  /// Goes forward one page in the browser history.
  Future<void> forward() async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized || !_canGoForward) {
      return;
    }
    try {
      await controller.goForward();
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
    }
  }

  /// Reloads the page on screen.
  Future<void> reload() async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized) {
      return;
    }
    try {
      _loading = true;
      await controller.reload();
      notifyListeners();
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
    }
  }

  /// Stops the page that is loading.
  Future<void> stopLoading() async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized) {
      return;
    }
    try {
      await controller.stop();
      _loading = false;
      notifyListeners();
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
    }
  }

  /// Opens my bookmarks page, or AO3's home page when the name is unknown.
  Future<bool> goHome({String? username}) async {
    final String clean = username?.trim() ?? '';
    final Uri target =
        clean.isEmpty ? Uri.parse(site) : Ao3Urls.bookmarkPage(clean, 1);
    return openPage(target);
  }

  /// The AO3 user name the engine shows, or null when signed out.
  @override
  Future<String?> signedInName() async {
    final bool started = await ensureStarted();
    if (!started) {
      return null;
    }
    final String? raw = await runScript('''
(function () {
  function clean(value) {
    var text = (value || '').replace(/^Hi,\\s*/i, '').replace(/!\$/, '').trim();
    return text;
  }
  var a = document.querySelector('#greeting a');
  if (a) {
    var href = a.getAttribute('href') || '';
    var m = href.match(/\\/users\\/([^\\/?#]+)/);
    if (m) {
      try { return decodeURIComponent(m[1]); } catch (e) { return m[1]; }
    }
    var text = clean(a.textContent);
    if (text) { return text; }
  }
  var loc = window.location.pathname || '';
  var u = loc.match(/^\\/users\\/([^\\/?#]+)/);
  if (u && u[1].toLowerCase() !== 'login' && u[1].toLowerCase() !== 'logout') {
    try { return decodeURIComponent(u[1]); } catch (e) { return u[1]; }
  }
  return '';
})();
''');
    if (raw == null) {
      return null;
    }
    final String clean = _cleanScriptText(raw);
    return clean.isEmpty ? null : clean;
  }

  /// The cookie text for the session, when the browser lets the app read it.
  Future<String?> sessionCookie() async => null;

  @override
  Future<bool> isReady() async {
    return supported && _initialized && _reason == null;
  }

  @override
  Future<String?> runScript(String script) async {
    final WebviewController? controller = _controller;
    if (!supported || controller == null || !_initialized || _reason != null) {
      return null;
    }
    try {
      final Object? raw = await controller.executeScript(script);
      if (raw == null) {
        return null;
      }
      return raw is String ? raw : raw.toString();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> clearCookies() async {
    final WebviewController? controller = _controller;
    if (!supported || controller == null || !_initialized) {
      return;
    }
    try {
      await controller.clearCookies();
    } on Object {
      // Nothing more can be done, and a sign-out must not fail the app.
    }
    // Clearing cookies does not change the page already on screen. Forget it
    // so the next start loads AO3 fresh as signed out.
    _atAo3 = false;
    _currentUrl = '';
    _canGoBack = false;
    _canGoForward = false;
    externalRequest.value = null;
    notifyListeners();
  }

  /// Clears cookies, cache and page storage. The library is not touched.
  Future<bool> resetBrowserData() async {
    final WebviewController? controller = _controller;
    if (!supported) {
      return false;
    }
    try {
      if (controller != null && _initialized) {
        await controller.clearCookies();
        await controller.clearCache();
        await controller.executeScript(
          'try { localStorage.clear(); sessionStorage.clear(); } '
          'catch (e) {}',
        );
      }
      externalRequest.value = null;
      _atAo3 = false;
      _currentUrl = '';
      _canGoBack = false;
      _canGoForward = false;
      notifyListeners();
      return true;
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
      return false;
    }
  }

  /// Starts the engine one time. Later calls wait for the same start.
  Future<void> _attach() {
    final Future<void>? running = _starting;
    if (running != null) {
      return running;
    }
    return _starting = _initialize();
  }

  Future<void> _initialize() async {
    if (!supported || _initialized) {
      return;
    }
    final WebviewController controller = _controller ?? WebviewController();
    _controller = controller;
    try {
      await controller.initialize();
      _initialized = true;
      _reason = null;
      _stateSubscription = controller.loadingState.listen((LoadingState state) {
        _loading = state == LoadingState.loading;
        notifyListeners();
      });
      _urlSubscription = controller.url.listen((String url) {
        _handleUrl(url);
      });
      _historySubscription =
          controller.historyChanged.listen((HistoryChanged state) {
        _canGoBack = state.canGoBack;
        _canGoForward = state.canGoForward;
        notifyListeners();
      });
      controller.onLoadError.listen((WebErrorStatus status) {
        _recordError('$status');
      });
      notifyListeners();
    } on Object catch (error) {
      _initialized = false;
      _reason = tr('screen.common.ao3.browser.the_built_in_browser_is_not',
          <String, String>{'value1': describeProblem(error).message});
      notifyListeners();
    }
  }

  void _handleUrl(String url) {
    _currentUrl = url;
    final Uri? uri = Uri.tryParse(url);
    final bool atAo3 = uri != null &&
        (uri.host == 'archiveofourown.org' ||
            uri.host.endsWith('.archiveofourown.org'));
    if (!atAo3 &&
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        !_blockingExternal) {
      // Links to other websites open in the regular browser after asking.
      _blockingExternal = true;
      externalRequest.value = url;
      final WebviewController? controller = _controller;
      unawaited(() async {
        try {
          await controller?.stop();
          if (_canGoBack) {
            await controller?.goBack();
          }
        } on Object {
          // If the page cannot go back, the browser stays stopped.
        }
        _currentUrl = '';
        notifyListeners();
        _blockingExternal = false;
      }());
      return;
    }
    _atAo3 = atAo3;
    notifyListeners();
  }

  void _recordError(String message) {
    _reason = tr('screen.common.ao3.browser.the_ao3_page_did_not_open',
        <String, String>{'value1': message});
    notifyListeners();
  }

  static String _cleanScriptText(String raw) {
    String text = raw.trim();
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      text = text.substring(1, text.length - 1);
    }
    return text.replaceAll(r'\"', '"').trim();
  }

  /// Loads one AO3 address and waits until the page has finished.
  Future<bool> _goTo(String url) async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized) {
      return false;
    }
    try {
      _loading = true;
      _reason = null;
      externalRequest.value = null;
      await controller.loadUrl(url);
    } on Object catch (error) {
      _recordError(describeProblem(error).message);
      return false;
    }
    // Wait for the page load, but never forever.
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 45));
    while (_loading && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if (_loading) {
      _reason = tr('screen.common.ao3.browser.the_page_did_not_load_in_time');
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  /// Frees the engine. Only for closing the app.
  Future<void> shutdown() async {
    await _stateSubscription?.cancel();
    await _urlSubscription?.cancel();
    await _historySubscription?.cancel();
    _stateSubscription = null;
    _urlSubscription = null;
    _historySubscription = null;
    final WebviewController? controller = _controller;
    _controller = null;
    _initialized = false;
    _starting = null;
    if (controller != null) {
      try {
        await controller.dispose();
      } on Object {
        // A browser that is already gone is not a problem.
      }
    }
  }
}

/// Puts the shared browser on screen as a texture. It is one pixel while
/// unseen, and full size when shown.
class _Ao3BrowserHost extends StatefulWidget {
  const _Ao3BrowserHost({required this.browser});

  final Ao3Browser browser;

  @override
  State<_Ao3BrowserHost> createState() => _Ao3BrowserHostState();
}

class _Ao3BrowserHostState extends State<_Ao3BrowserHost> {
  @override
  void initState() {
    super.initState();
    widget.browser.ensureStarted();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.browser.embedded,
      builder: (BuildContext context, bool embedded, Widget? child) {
        if (embedded) {
          // A screen shows the same engine inside its own layout.
          return const SizedBox.shrink();
        }
        return ValueListenableBuilder<bool>(
          valueListenable: widget.browser.presented,
          builder: (BuildContext context, bool shown, Widget? child) =>
              IgnorePointer(
            ignoring: !shown,
            child: ExcludeSemantics(
              excluding: !shown,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: shown ? double.infinity : 1,
                  height: shown ? double.infinity : 1,
                  child: child,
                ),
              ),
            ),
          ),
          child: AnimatedBuilder(
            animation: widget.browser,
            builder: (BuildContext context, Widget? child) {
              final WebviewController? controller = widget.browser._controller;
              if (controller == null || !widget.browser._initialized) {
                return const SizedBox.shrink();
              }
              return Webview(controller);
            },
          ),
        );
      },
    );
  }
}

/// Shows the one shared engine inside a screen, such as the page import.
class _Ao3EmbeddedHost extends StatefulWidget {
  const _Ao3EmbeddedHost({required this.browser});

  final Ao3Browser browser;

  @override
  State<_Ao3EmbeddedHost> createState() => _Ao3EmbeddedHostState();
}

class _Ao3EmbeddedHostState extends State<_Ao3EmbeddedHost> {
  @override
  void initState() {
    super.initState();
    widget.browser.embedded.value = true;
    widget.browser.presented.value = false;
    widget.browser.ensureStarted();
  }

  @override
  void dispose() {
    widget.browser.embedded.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: AnimatedBuilder(
        animation: widget.browser,
        builder: (BuildContext context, Widget? child) {
          final WebviewController? controller = widget.browser._controller;
          if (controller == null || !widget.browser._initialized) {
            return const Center(child: CircularProgressIndicator());
          }
          return Webview(controller);
        },
      ),
    );
  }
}
