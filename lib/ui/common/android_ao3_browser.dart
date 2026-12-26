/// One shared AO3 browser on Android, for sign-in, reads and controls.
///
/// Why this exists: AO3 is behind Cloudflare. The app reads pages inside this
/// shared web view, with the same cookie store as the sign-in page. No cookie
/// is copied out, and nothing here tries to pass a check.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/webview_page_source.dart';
import '../../core/i18n/strings.dart';

class AndroidAo3Browser extends ChangeNotifier
    implements Ao3ShownPageChannel, Ao3BrowserIdentity {
  AndroidAo3Browser._();

  /// The one web view.
  static final AndroidAo3Browser instance = AndroidAo3Browser._();

  static const String site = 'https://archiveofourown.org';
  static const String loginPage = 'https://archiveofourown.org/users/login';

  /// True on the only platform this file is for.
  static bool get supported => Platform.isAndroid;

  /// True while a screen shows the web view, so the shell hides its own copy.
  final ValueNotifier<bool> presented = ValueNotifier<bool>(false);

  /// True while a screen shows the web view inside its own layout.
  final ValueNotifier<bool> embedded = ValueNotifier<bool>(false);

  /// Set when a link to a website outside AO3 was clicked.
  final ValueNotifier<String?> externalRequest = ValueNotifier<String?>(null);

  WebViewController? _controller;
  bool _ready = false;
  String? _reason;
  String _currentUrl = '';
  bool _canGoBack = false;
  bool _canGoForward = false;
  Completer<void>? _pageDone;
  Future<bool>? _starting;

  /// True when the web view has an AO3 page. A blank area means it has none.
  bool get showsPage => supported && _ready && _reason == null;

  String get currentUrl => _currentUrl;

  String? get unavailableReason => _reason;

  /// Puts the hidden web view in the widget tree. The app shell calls this once.
  Widget buildHost() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _AndroidHost(browser: this);
  }

  /// Shows the shared web view inside a screen, such as page-by-page import.
  Widget buildEmbeddedView() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _AndroidEmbeddedHost(browser: this);
  }

  /// Makes the web view full size, because a person must finish a check.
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

  /// Loads one AO3 page in the shared web view and waits for it.
  @override
  Future<bool> openPage(Uri uri) async {
    if (!supported || !Ao3Urls.isAo3Url(uri.toString())) {
      return false;
    }
    final bool started = await ensureStarted();
    if (!started) {
      return false;
    }
    await _load(uri);
    return _ready;
  }

  /// Makes the current page visible for a person.
  @override
  Future<void> present() async {
    if (supported) {
      embedded.value = false;
      presented.value = true;
    }
  }

  /// Puts the web view back in its small corner.
  void hide() {
    presented.value = false;
  }

  /// Starts the web view and leaves it on AO3, ready to read pages.
  @override
  Future<bool> ensureStarted() {
    if (!supported) {
      _reason ??= tr('screen.common.ao3.browser.the_built_in_browser_is_used');
      return Future<bool>.value(false);
    }
    final Future<bool>? running = _starting;
    if (running != null) {
      return running;
    }
    final Future<bool> started = _start();
    _starting = started;
    // A failed start must be able to try again later.
    started.then((bool ok) {
      if (!ok) {
        _starting = null;
      }
    });
    return started;
  }

  Future<bool> _start() async {
    if (_ready) {
      return true;
    }
    try {
      final WebViewController controller = _controller ?? WebViewController();
      _controller = controller;
      if (_pageDone == null) {
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.setBackgroundColor(const Color(0x00000000));
        await controller.setNavigationDelegate(NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri != null &&
                (uri.scheme == 'http' || uri.scheme == 'https') &&
                !Ao3Urls.isAo3Url(request.url)) {
              externalRequest.value = request.url;
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onUrlChange: (UrlChange change) {
            final String? url = change.url;
            if (url != null && url.isNotEmpty) {
              _currentUrl = url;
              _refreshHistory();
              notifyListeners();
            }
          },
          onPageStarted: (String url) {
            _currentUrl = url;
            _ready = false;
            notifyListeners();
          },
          onPageFinished: (String url) {
            _currentUrl = url;
            final Uri? uri = Uri.tryParse(url);
            final bool atAo3 = uri != null &&
                (uri.host == 'archiveofourown.org' ||
                    uri.host.endsWith('.archiveofourown.org'));
            _ready = atAo3;
            if (atAo3) {
              _reason = null;
            }
            _refreshHistory();
            final Completer<void>? done = _pageDone;
            if (done != null && !done.isCompleted) {
              done.complete();
            }
            notifyListeners();
          },
          onWebResourceError: (WebResourceError error) {
            // A failed sub-resource is not a failed page. The page itself ends
            // with onPageFinished, or with the wait below.
            if (error.isForMainFrame ?? true) {
              _reason = tr(
                  'screen.common.ao3.browser.the_ao3_page_did_not_open',
                  <String, String>{'value1': error.description});
              notifyListeners();
            }
          },
        ));
      }
      await _load(Uri.parse(site));
      return _ready;
    } on Object catch (error) {
      _ready = false;
      _reason = tr('screen.common.ao3.browser.the_built_in_browser_is_not',
          <String, String>{'value1': describeProblem(error).message});
      notifyListeners();
      return false;
    }
  }

  Future<void> _refreshHistory() async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return;
    }
    try {
      _canGoBack = await controller.canGoBack();
      _canGoForward = await controller.canGoForward();
    } on Object {
      // History may not be ready yet.
    }
  }

  bool get canGoBack => _canGoBack;

  bool get canGoForward => _canGoForward;

  /// Loads one AO3 address and waits until the page has finished, or 45 s.
  Future<bool> _load(Uri uri) async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return false;
    }
    final Completer<void> done = Completer<void>();
    _pageDone = done;
    _ready = false;
    externalRequest.value = null;
    try {
      await controller.loadRequest(uri);
    } on Object catch (error) {
      _reason = tr('screen.common.ao3.browser.the_ao3_page_did_not_open',
          <String, String>{'value1': describeProblem(error).message});
      notifyListeners();
      return false;
    }
    await done.future.timeout(
      const Duration(seconds: 45),
      onTimeout: () {},
    );
    return true;
  }

  Future<void> back() async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return;
    }
    try {
      if (await controller.canGoBack()) {
        await controller.goBack();
      }
    } on Object {
      // A history step that fails leaves the page as it was.
    }
  }

  Future<void> forward() async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return;
    }
    try {
      if (await controller.canGoForward()) {
        await controller.goForward();
      }
    } on Object {
      // A history step that fails leaves the page as it was.
    }
  }

  Future<void> reload() async {
    try {
      await _controller?.reload();
    } on Object {
      // Reloading a broken page is not fatal.
    }
  }

  Future<void> stopLoading() async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return;
    }
    try {
      await controller.runJavaScript('window.stop();');
    } on Object {
      // Stopping is best effort.
    }
  }

  Future<bool> goHome({String? username}) async {
    final String clean = username?.trim() ?? '';
    final Uri target =
        clean.isEmpty ? Uri.parse(site) : Ao3Urls.bookmarkPage(clean, 1);
    return openPage(target);
  }

  /// The AO3 user name the page shows, or null when signed out.
  @override
  Future<String?> signedInName() async {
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
    final String clean = raw.replaceAll('"', '').trim();
    return clean.isEmpty ? null : clean;
  }

  /// Reads the AO3 session cookie from the shared web view's cookie store.
  Future<String?> sessionCookie() async {
    try {
      final List<WebViewCookie> cookies =
          await WebViewCookieManager().getCookies(domain: Uri.parse(site));
      final String value = cookies
          .where((WebViewCookie c) => c.value.trim().isNotEmpty)
          .map((WebViewCookie c) => '${c.name}=${c.value}')
          .join('; ');
      return value.contains('_otwarchive_session') ? value : null;
    } on Object {
      return null;
    }
  }

  /// Clears cookies, cache and local storage. The library is not touched.
  Future<bool> resetBrowserData() async {
    if (!supported) {
      return false;
    }
    try {
      await WebViewCookieManager().clearCookies();
    } on Object {
      // Keep clearing the other browser data.
    }
    try {
      await _controller?.clearCache();
      await _controller?.clearLocalStorage();
      await _controller?.runJavaScript(
        'try { localStorage.clear(); sessionStorage.clear(); } '
        'catch (e) {}',
      );
    } on Object {
      // The web view may not be started yet.
    }
    externalRequest.value = null;
    _ready = false;
    _reason = null;
    _currentUrl = '';
    _canGoBack = false;
    _canGoForward = false;
    _starting = null;
    notifyListeners();
    return true;
  }

  @override
  Future<bool> isReady() async => supported && _ready && _reason == null;

  @override
  Future<String?> runScript(String script) async {
    final WebViewController? controller = _controller;
    if (!supported || controller == null) {
      return null;
    }
    try {
      final Object raw = await controller.runJavaScriptReturningResult(script);
      return _asText(raw);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> clearCookies() async {
    if (!supported) {
      return;
    }
    try {
      await WebViewCookieManager().clearCookies();
    } on Object {
      // A sign-out must not fail the app because the browser is gone.
    }
    _ready = false;
    _currentUrl = '';
    _canGoBack = false;
    _canGoForward = false;
    _starting = null;
    externalRequest.value = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
  }

  /// Android gives a string result back as JSON text, for example `"text"`.
  static String? _asText(Object? raw) {
    if (raw == null) {
      return null;
    }
    if (raw is! String) {
      return raw.toString();
    }
    final String text = raw;
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      try {
        final Object? decoded = jsonDecode(text);
        if (decoded is String) {
          return decoded;
        }
      } on Object {
        // Not JSON after all: use it as it is.
      }
    }
    return text;
  }
}

/// Puts the shared web view in the tree so the engine has a real surface.
class _AndroidHost extends StatefulWidget {
  const _AndroidHost({required this.browser});

  final AndroidAo3Browser browser;

  @override
  State<_AndroidHost> createState() => _AndroidHostState();
}

class _AndroidHostState extends State<_AndroidHost> {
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
              final WebViewController? controller = widget.browser._controller;
              if (controller == null) {
                return const SizedBox.shrink();
              }
              return WebViewWidget(controller: controller);
            },
          ),
        );
      },
    );
  }
}

/// Shows the one shared Android web view inside a screen.
class _AndroidEmbeddedHost extends StatefulWidget {
  const _AndroidEmbeddedHost({required this.browser});

  final AndroidAo3Browser browser;

  @override
  State<_AndroidEmbeddedHost> createState() => _AndroidEmbeddedHostState();
}

class _AndroidEmbeddedHostState extends State<_AndroidEmbeddedHost> {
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
          final WebViewController? controller = widget.browser._controller;
          if (controller == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return WebViewWidget(controller: controller);
        },
      ),
    );
  }
}
