/// The browser window used by the page-by-page import.
///
/// It is a normal built-in browser: I sign in and turn AO3's pages myself. The
/// app only reads the page that is already on screen, with a script. It never
/// loads a bookmarks page on its own.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart' as mobile;
import 'package:webview_windows/webview_windows.dart' as windows;

import '../../core/ao3/page_import/page_import_progress.dart';

/// A browser the screen can show and read.
abstract class PageImportBrowser {
  /// False when this platform has no browser to show.
  bool get supported => true;

  /// Shows AO3's bookmarks page once. After that the person turns the pages.
  Future<void> open();

  /// The page on screen now, or null when the browser is not ready.
  Future<PageSnapshot?> snapshot();

  /// The browser view, for the screen.
  Widget view();

  void dispose();
}

/// Picks the browser for this platform.
PageImportBrowser createPageImportBrowser() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return _AndroidPageImportBrowser();
  }
  if (defaultTargetPlatform == TargetPlatform.windows) {
    return _WindowsPageImportBrowser();
  }
  return _UnsupportedPageImportBrowser();
}

/// Turns a script's string answer into the text itself.
String _scriptText(Object? raw) {
  if (raw == null) {
    return '';
  }
  if (raw is! String) {
    return raw.toString();
  }
  if (raw.length >= 2 && raw.startsWith('"') && raw.endsWith('"')) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is String) {
        return decoded;
      }
    } on Object {
      // Not JSON after all.
    }
  }
  return raw;
}

const String _urlScript = 'window.location.href';
const String _htmlScript = 'document.documentElement.outerHTML';

/// Android: webview_flutter, which shares the app's cookie store.
class _AndroidPageImportBrowser implements PageImportBrowser {
  @override
  bool get supported => true;

  final mobile.WebViewController _controller = mobile.WebViewController();
  bool _opened = false;

  @override
  Future<void> open() async {
    if (_opened) {
      return;
    }
    _opened = true;
    await _controller.setJavaScriptMode(mobile.JavaScriptMode.unrestricted);
    await _controller.loadRequest(Uri.parse(
      'https://archiveofourown.org/users/me/bookmarks',
    ));
  }

  @override
  Future<PageSnapshot?> snapshot() async {
    try {
      final Object url = await _controller.runJavaScriptReturningResult(
        _urlScript,
      );
      final Object html = await _controller.runJavaScriptReturningResult(
        _htmlScript,
      );
      return PageSnapshot(url: _scriptText(url), html: _scriptText(html));
    } on Object {
      return null;
    }
  }

  @override
  Widget view() => mobile.WebViewWidget(controller: _controller);

  @override
  void dispose() {
    // The platform web view closes with the screen.
  }
}

/// Windows: WebView2, the same engine as the sign-in screen.
class _WindowsPageImportBrowser implements PageImportBrowser {
  @override
  bool get supported => true;

  final windows.WebviewController _controller = windows.WebviewController();
  bool _ready = false;

  @override
  Future<void> open() async {
    if (_ready) {
      return;
    }
    await _controller.initialize();
    _ready = true;
    await _controller.loadUrl(
      'https://archiveofourown.org/users/me/bookmarks',
    );
  }

  @override
  Future<PageSnapshot?> snapshot() async {
    if (!_ready) {
      return null;
    }
    try {
      final Object? url = await _controller.executeScript(_urlScript);
      final Object? html = await _controller.executeScript(_htmlScript);
      return PageSnapshot(url: _scriptText(url), html: _scriptText(html));
    } on Object {
      return null;
    }
  }

  @override
  Widget view() => windows.Webview(_controller);

  @override
  void dispose() {
    if (_ready) {
      _controller.dispose();
      _ready = false;
    }
  }
}

/// A desktop other than Windows has no built-in browser to show.
class _UnsupportedPageImportBrowser implements PageImportBrowser {
  @override
  bool get supported => false;

  @override
  Future<void> open() async {}

  @override
  Future<PageSnapshot?> snapshot() async => null;

  @override
  Widget view() => const SizedBox.shrink();

  @override
  void dispose() {}
}
