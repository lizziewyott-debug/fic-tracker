/// One hidden AO3 browser on Android, for reads that use my real session.
///
/// Why this exists: AO3 is behind Cloudflare. A request from the app's own HTTP
/// client looks like a small program, not like the browser I signed in with,
/// and it can be checked or blocked. So on Android the app reads pages inside a
/// web view instead: a `fetch` inside an AO3 page sends the session cookie by
/// itself, and Cloudflare sees the same browser engine as the sign-in screen.
///
/// The web view is a normal app web view, in a corner one pixel square. It uses
/// the app's cookie store, so the sign-in screen and this reader share the
/// session. No cookie is copied out, and nothing here tries to pass a check.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/webview_page_source.dart';
import '../../core/i18n/strings.dart';

class AndroidAo3Browser implements Ao3ShownPageChannel {
  AndroidAo3Browser._();

  /// The one web view.
  static final AndroidAo3Browser instance = AndroidAo3Browser._();

  static const String site = 'https://archiveofourown.org';

  /// True on the only platform this file is for.
  static bool get supported => Platform.isAndroid;

  /// True while a screen shows the web view, so the shell hides its own copy.
  final ValueNotifier<bool> presented = ValueNotifier<bool>(false);

  WebViewController? _controller;
  bool _ready = false;
  String? _reason;
  Completer<void>? _pageDone;
  Future<bool>? _starting;

  /// True when the web view has an AO3 page. A blank area means it has none.
  bool get showsPage => supported && _ready && _reason == null;

  /// Puts the hidden web view in the widget tree. The app shell calls this once.
  Widget buildHost() {
    if (!supported) {
      return const SizedBox.shrink();
    }
    return _AndroidHost(browser: this);
  }

  /// Makes the web view full size, because a person must finish a check.
  ///
  /// The same web view is used, so the check's cookie is there for the reader.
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

  /// Loads one AO3 page in the signed-in web view and waits for it.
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
          onPageFinished: (String url) {
            final Uri? uri = Uri.tryParse(url);
            final bool atAo3 = uri != null &&
                (uri.host == 'archiveofourown.org' ||
                    uri.host.endsWith('.archiveofourown.org'));
            _ready = atAo3;
            if (atAo3) {
              // The page loaded, so an earlier error is history.
              _reason = null;
            }
            final Completer<void>? done = _pageDone;
            if (done != null && !done.isCompleted) {
              done.complete();
            }
          },
          onWebResourceError: (WebResourceError error) {
            // A failed sub-resource is not a failed page. The page itself ends
            // with onPageFinished, or with the wait below.
            if (error.isForMainFrame ?? true) {
              _reason = tr(
                  'screen.common.ao3.browser.the_ao3_page_did_not_open',
                  <String, String>{'value1': error.description});
            }
          },
        ));
      }
      await _load(Uri.parse(site));
      return _ready;
    } on Object catch (error) {
      _ready = false;
      _reason = tr('screen.common.ao3.browser.the_built_in_browser_is_not',
          <String, String>{'value1': '$error'});
      return false;
    }
  }

  /// Loads one AO3 address and waits until the page has finished, or 45 s.
  Future<bool> _load(Uri uri) async {
    final WebViewController? controller = _controller;
    if (controller == null) {
      return false;
    }
    final Completer<void> done = Completer<void>();
    _pageDone = done;
    _ready = false;
    try {
      await controller.loadRequest(uri);
    } on Object catch (error) {
      _reason = tr('screen.common.ao3.browser.the_ao3_page_did_not_open',
          <String, String>{'value1': '$error'});
      return false;
    }
    await done.future.timeout(
      const Duration(seconds: 45),
      onTimeout: () {},
    );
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
  }

  /// Android gives a string result back as JSON text, for example `"text"`.
  /// The reader wants the text itself.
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

/// Puts the hidden web view in the tree so the engine has a real surface.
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
    widget.browser.ensureStarted().then((bool _) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final WebViewController? controller = widget.browser._controller;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    // One pixel, no pointer, no screen-reader stop while the reader works
    // unseen. A check makes the same web view full size, in this same place:
    // the widget is never moved to another screen.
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
        child: WebViewWidget(controller: controller),
      ),
    );
  }
}
