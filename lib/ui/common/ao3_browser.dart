/// One signed-in AO3 browser engine for the whole app, on Windows.
///
/// The engine stays alive while Fic Tracker runs, in a corner of the screen
/// that takes no space. It is used for two things:
/// - the AO3 sign-in page, where I type my own name and password;
/// - reading AO3 pages for a sync, because that engine already has my session.
///
/// On Android there is no such engine: Android reads the session cookie with
/// the normal web view and uses [Ao3Client]. This file must never crash when
/// the browser is missing, for example when the Microsoft WebView2 runtime is
/// not installed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/webview_page_source.dart';
import '../../core/i18n/strings.dart';

class Ao3Browser implements Ao3ShownPageChannel {
  Ao3Browser._();

  /// The one engine.
  static final Ao3Browser instance = Ao3Browser._();

  static const String site = 'https://archiveofourown.org';
  static const String loginPage = 'https://archiveofourown.org/users/login';

  /// True while a screen shows the engine, so the shell hides its own copy.
  final ValueNotifier<bool> presented = ValueNotifier<bool>(false);

  WebviewController? _controller;
  bool _initialized = false;
  bool _loading = false;
  bool _atAo3 = false;
  String? _reason;
  Future<void>? _starting;
  StreamSubscription<LoadingState>? _stateSubscription;
  StreamSubscription<String>? _urlSubscription;

  /// True on the only platform this file is for.
  static bool get supported => Platform.isWindows;

  /// Why the engine is not usable, in plain words. Null when it is fine.
  String? get unavailableReason => _reason;

  /// True when the engine has an AO3 page. A blank area means it has none.
  bool get showsPage =>
      supported && _initialized && _reason == null && _currentUrl.isNotEmpty;

  /// The page the engine is on right now.
  String get currentUrl => _currentUrl;
  String _currentUrl = '';

  /// Makes the engine full size, because a person must finish a check.
  ///
  /// The same engine is used, so the check's cookie is there for the reader.
  /// It is never copied to a second window: it only changes size. That way no
  /// page is loaded twice and no cookie is lost.
  Future<bool> show() async {
    if (!supported) {
      return false;
    }
    presented.value = true;
    final bool started = await ensureStarted();
    if (started) {
      // Show the page that is already there, for example a browser check.
      // Loading a bookmarks address here would only ask AO3 again.
      return true;
    }
    // Nothing to show: give the app its screen back.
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
      presented.value = true;
    }
  }

  /// Puts the engine back in its small corner.
  void hide() {
    presented.value = false;
  }

  /// Puts the tiny browser in the widget tree. The app shell calls this once.
  ///
  /// The engine needs a real place on screen even when it is not seen, so the
  /// host is one pixel square and ignored by the pointer and the screen reader.
  Widget buildHost() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _Ao3BrowserHost(browser: this);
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
    if (!_atAo3) {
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

  /// True when the engine shows a signed-in AO3 page.
  ///
  /// AO3 shows my user name in the page header when I am signed in. Reading
  /// that is a local check: it costs one page load, not one AO3 request.
  Future<bool> hasSession() async {
    final bool started = await ensureStarted();
    if (!started) {
      return false;
    }
    final String? name = await runScript(
      '(function () { var a = document.querySelector("#greeting a"); return a ? a.textContent.trim() : "";})();',
    );
    return name != null && name.trim().isNotEmpty;
  }

  /// The AO3 user name the engine shows, or null when signed out.
  Future<String?> signedInName() async {
    final bool started = await ensureStarted();
    if (!started) {
      return null;
    }
    final String? name = await runScript(
      '(function () { var a = document.querySelector("#greeting a"); return a ? a.textContent.trim() : "";})();',
    );
    if (name == null) {
      return null;
    }
    final String clean = name.trim();
    return clean.isEmpty ? null : clean;
  }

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
    _atAo3 = false;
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
      _stateSubscription = controller.loadingState.listen((LoadingState state) {
        _loading = state == LoadingState.loading;
      });
      _urlSubscription = controller.url.listen((String url) {
        _currentUrl = url;
        final Uri? uri = Uri.tryParse(url);
        _atAo3 = uri != null &&
            (uri.host == 'archiveofourown.org' ||
                uri.host.endsWith('.archiveofourown.org'));
      });
    } on Object catch (error) {
      _initialized = false;
      _reason = tr('screen.common.ao3.browser.the_built_in_browser_is_not',
          <String, String>{'value1': '$error'});
    }
  }

  /// Loads one AO3 address and waits until the page has finished.
  Future<bool> _goTo(String url) async {
    final WebviewController? controller = _controller;
    if (controller == null || !_initialized) {
      return false;
    }
    try {
      _loading = true;
      await controller.loadUrl(url);
    } on Object catch (error) {
      _reason = tr('screen.common.ao3.browser.the_ao3_page_did_not_open',
          <String, String>{'value1': '$error'});
      return false;
    }
    // Wait for the page load, but never forever.
    final DateTime deadline = DateTime.now().add(const Duration(seconds: 45));
    while (_loading && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if (_loading) {
      _reason = tr('screen.common.ao3.browser.the_page_did_not_load_in_time');
      return false;
    }
    return true;
  }

  /// Frees the engine. Only for tests and for closing the app.
  Future<void> dispose() async {
    await _stateSubscription?.cancel();
    await _urlSubscription?.cancel();
    _stateSubscription = null;
    _urlSubscription = null;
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

/// Puts the tiny browser on screen so the engine has a real surface.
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
    widget.browser.ensureStarted().then((bool _) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final WebviewController? controller = widget.browser._controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    // One pixel, no pointer, no screen-reader stop while the reader works
    // unseen. A check makes the same engine full size, in this same place: the
    // widget is never moved to another screen.
    return Align(
      alignment: Alignment.topLeft,
      child: ValueListenableBuilder<bool>(
        valueListenable: widget.browser.presented,
        builder: (BuildContext context, bool shown, Widget? child) =>
            IgnorePointer(
          ignoring: !shown,
          child: ExcludeSemantics(
            excluding: !shown,
            child: SizedBox(
              width: shown ? double.infinity : 1,
              height: shown ? double.infinity : 1,
              child: child,
            ),
          ),
        ),
        child: Webview(controller),
      ),
    );
  }
}
