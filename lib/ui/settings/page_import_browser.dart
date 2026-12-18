/// The browser window used by the page-by-page import.
///
/// The real browser is the app's one shared AO3 browser: the same engine as
/// sign-in and automatic import. No second browser is made, so cookies and the
/// sign-in stay together and two WebView engines cannot fight over the screen.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/page_import/page_import_progress.dart';
import '../common/android_ao3_browser.dart';
import '../common/ao3_browser.dart';

/// A browser the screen can show and read.
///
/// A test passes a fake. Every control method has a safe default, so a simple
/// fake still works.
abstract class PageImportBrowser {
  /// False when this platform has no browser to show.
  bool get supported => true;

  /// Shows [start] in the browser once.
  Future<void> open(Uri start);

  /// The page on screen now, or null when the browser is not ready.
  Future<PageSnapshot?> snapshot();

  /// The browser view, for the screen.
  Widget view();

  void dispose();

  /// True when there is an earlier page in the browser history.
  Future<bool> canGoBack() async => false;

  /// True when there is a later page in the browser history.
  Future<bool> canGoForward() async => false;

  /// The address of the page on screen.
  Future<String> currentAddress() async => '';

  Future<void> back() async {}

  Future<void> forward() async {}

  Future<void> reload() async {}

  Future<void> stop() async {}

  /// Opens my bookmarks page, or AO3's home page when the name is unknown.
  Future<void> home(String? username) async {
    await open(
      username == null
          ? Uri.parse(Ao3Urls.site)
          : Ao3Urls.bookmarkPage(username, 1),
    );
  }

  /// The AO3 user name the signed-in page shows, when it can be read.
  Future<String?> signedInName() async => null;

  /// Saves the page on screen as an HTML file on this device.
  Future<String?> savePage({Directory? folder}) async => null;

  /// Clears cookies and browser storage. Never touches the library.
  Future<void> resetBrowserData() async {}

  /// Changes when the browser state (address, back, forward) may have changed.
  Listenable? get changes => null;

  /// Set when a link to another website tries to leave AO3.
  ValueListenable<String?>? get externalRequest => null;

  void clearExternalRequest() {}
}

/// Picks the shared browser for this platform.
PageImportBrowser createPageImportBrowser() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return _SharedAndroidBrowser();
  }
  if (defaultTargetPlatform == TargetPlatform.windows) {
    return _SharedWindowsBrowser();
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

/// Saves the current page's HTML in a local folder. No network is used.
Future<String?> savePageToLocalFile({
  required Future<String?> Function() readHtml,
  Directory? folder,
  DateTime? now,
}) async {
  final String? html = await readHtml();
  if (html == null || html.trim().isEmpty) {
    return null;
  }
  final Directory target;
  if (folder != null) {
    target = folder;
  } else {
    final Directory documents = await getApplicationDocumentsDirectory();
    target = Directory(p.join(documents.path, 'FicTracker', 'saved-pages'));
  }
  await target.create(recursive: true);
  final DateTime stamp = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  // The file name never contains a user name or a page title.
  final String name =
      'ao3-page-${stamp.year}${two(stamp.month)}${two(stamp.day)}'
      '-${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}.html';
  final File file = File(p.join(target.path, name));
  await file.writeAsString(html, flush: true);
  return file.path;
}

/// Windows: delegates to the app's one WebView2 engine.
class _SharedWindowsBrowser implements PageImportBrowser {
  Ao3Browser get _browser => Ao3Browser.instance;

  @override
  bool get supported => Ao3Browser.supported;

  @override
  Future<void> open(Uri start) async {
    await _browser.ensureStarted();
    await _browser.openPage(start);
  }

  @override
  Future<PageSnapshot?> snapshot() async {
    if (!await _browser.ensureStarted()) {
      return null;
    }
    final String? url = await _browser.runScript(_urlScript);
    final String? html = await _browser.runScript(_htmlScript);
    if (url == null && html == null) {
      return null;
    }
    return PageSnapshot(
      url: _scriptText(url),
      html: _scriptText(html),
    );
  }

  @override
  Widget view() => _browser.buildEmbeddedView();

  @override
  void dispose() {
    _browser.embedded.value = false;
  }

  @override
  Future<bool> canGoBack() async => _browser.canGoBack;

  @override
  Future<bool> canGoForward() async => _browser.canGoForward;

  @override
  Future<String> currentAddress() async => _browser.currentUrl;

  @override
  Future<void> back() => _browser.back();

  @override
  Future<void> forward() => _browser.forward();

  @override
  Future<void> reload() => _browser.reload();

  @override
  Future<void> stop() => _browser.stopLoading();

  @override
  Future<void> home(String? username) async {
    await _browser.goHome(username: username);
  }

  @override
  Future<String?> signedInName() => _browser.signedInName();

  @override
  Future<String?> savePage({Directory? folder}) => savePageToLocalFile(
        readHtml: () async => _browser.runScript(_htmlScript),
        folder: folder,
      );

  @override
  Future<void> resetBrowserData() => _browser.resetBrowserData();

  @override
  Listenable? get changes => _browser;

  @override
  ValueListenable<String?>? get externalRequest => _browser.externalRequest;

  @override
  void clearExternalRequest() => _browser.externalRequest.value = null;
}

/// Android: delegates to the app's one shared WebView.
class _SharedAndroidBrowser implements PageImportBrowser {
  AndroidAo3Browser get _browser => AndroidAo3Browser.instance;

  @override
  bool get supported => AndroidAo3Browser.supported;

  @override
  Future<void> open(Uri start) async {
    await _browser.ensureStarted();
    await _browser.openPage(start);
  }

  @override
  Future<PageSnapshot?> snapshot() async {
    if (!await _browser.ensureStarted()) {
      return null;
    }
    final String? url = await _browser.runScript(_urlScript);
    final String? html = await _browser.runScript(_htmlScript);
    if (url == null && html == null) {
      return null;
    }
    return PageSnapshot(
      url: _scriptText(url),
      html: _scriptText(html),
    );
  }

  @override
  Widget view() => _browser.buildEmbeddedView();

  @override
  void dispose() {
    _browser.embedded.value = false;
  }

  @override
  Future<bool> canGoBack() async => _browser.canGoBack;

  @override
  Future<bool> canGoForward() async => _browser.canGoForward;

  @override
  Future<String> currentAddress() async => _browser.currentUrl;

  @override
  Future<void> back() => _browser.back();

  @override
  Future<void> forward() => _browser.forward();

  @override
  Future<void> reload() => _browser.reload();

  @override
  Future<void> stop() => _browser.stopLoading();

  @override
  Future<void> home(String? username) => _browser.goHome(username: username);

  @override
  Future<String?> signedInName() => _browser.signedInName();

  @override
  Future<String?> savePage({Directory? folder}) => savePageToLocalFile(
        readHtml: () async => _browser.runScript(_htmlScript),
        folder: folder,
      );

  @override
  Future<void> resetBrowserData() => _browser.resetBrowserData();

  @override
  Listenable? get changes => _browser;

  @override
  ValueListenable<String?>? get externalRequest => _browser.externalRequest;

  @override
  void clearExternalRequest() => _browser.externalRequest.value = null;
}

/// A desktop other than Windows has no built-in browser to show.
class _UnsupportedPageImportBrowser extends PageImportBrowser {
  @override
  bool get supported => false;

  @override
  Future<void> open(Uri start) async {}

  @override
  Future<PageSnapshot?> snapshot() async => null;

  @override
  Widget view() => const SizedBox.shrink();

  @override
  void dispose() {}
}
