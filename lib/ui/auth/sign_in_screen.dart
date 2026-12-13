/// The AO3 sign-in window.
///
/// The app shows AO3's own login page. You type your name and password there,
/// so Fic Tracker never sees or saves your password. When AO3 accepts the
/// sign-in, the app keeps only the session cookie, in encrypted storage.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart';

import '../../core/auth/session.dart';
import '../../core/i18n/strings.dart';

/// What the sign-in window returns.
class Ao3SignInResult {
  /// AO3 accepted the sign-in and a session was saved.
  const Ao3SignInResult.signedIn(Ao3Session this.session)
      : username = null,
        problem = null;

  /// The sign-in did not finish, or the session could not be read.
  const Ao3SignInResult.failed(String this.problem)
      : session = null,
        username = null;

  /// Signed in, but the session cannot be handed to the rest of the app.
  /// Only a message and the AO3 user name come back.
  const Ao3SignInResult.signedInWithoutSession(
      String this.username, String this.problem)
      : session = null;

  final Ao3Session? session;
  final String? username;
  final String? problem;

  bool get isSuccess => session != null;
}

/// The sign-in page and the cookie hand-over.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key, required this.store});

  /// Where the session is saved when AO3 accepts the sign-in.
  final SessionStore store;

  static const String loginUrl = 'https://archiveofourown.org/users/login';
  static const String ao3Host = 'archiveofourown.org';

  Future<void> _close(BuildContext context, Ao3SignInResult? result) async {
    if (!context.mounted) {
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget body;
    if (Platform.isWindows) {
      body = _WindowsSignIn(
          store: store, onClose: (Ao3SignInResult? r) => _close(context, r));
    } else if (Platform.isAndroid) {
      body = _AndroidSignIn(
          store: store, onClose: (Ao3SignInResult? r) => _close(context, r));
    } else {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('screen.auth.sign.in.screen.the_sign_in_window_works_on'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.auth.sign.in.screen.sign_in_to_ao3')),
        leading: Semantics(
          button: true,
          label: tr('screen.auth.sign.in.screen.close_sign_in_without_saving'),
          child: IconButton(
            icon: const Icon(Icons.close),
            tooltip: tr('screen.auth.sign.in.screen.close_sign_in'),
            onPressed: () => _close(context, null),
          ),
        ),
      ),
      body: Column(
        children: <Widget>[
          Material(
            color: theme.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.lock_outline,
                      size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('screen.auth.sign.in.screen.type_your_ao3_name_and_password'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

/// Android: webview_flutter, with the cookie manager.
class _AndroidSignIn extends StatefulWidget {
  const _AndroidSignIn({required this.store, required this.onClose});

  final SessionStore store;
  final ValueChanged<Ao3SignInResult?> onClose;

  @override
  State<_AndroidSignIn> createState() => _AndroidSignInState();
}

class _AndroidSignInState extends State<_AndroidSignIn> {
  late final WebViewController _controller;
  bool _finished = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: _onPageFinished,
        ),
      )
      ..loadRequest(Uri.parse(SignInScreen.loginUrl));
  }

  Future<void> _onPageFinished(String url) async {
    if (_finished || _checking) {
      return;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) {
      return;
    }
    if (!uri.host.endsWith(SignInScreen.ao3Host)) {
      return;
    }
    if (uri.path.startsWith('/users/login')) {
      // Still on the form: nothing to do yet.
      return;
    }
    await _tryFinish();
  }

  /// Reads the AO3 cookies and turns them into a session.
  Future<void> _tryFinish() async {
    if (_finished || _checking) {
      return;
    }
    _checking = true;
    try {
      final List<WebViewCookie> cookies = await WebViewCookieManager()
          .getCookies(domain: Uri.parse('https://${SignInScreen.ao3Host}'));
      final String header = cookies
          .where((WebViewCookie c) => c.value.trim().isNotEmpty)
          .map((WebViewCookie c) => '${c.name}=${c.value}')
          .join('; ');
      final bool hasSession = header.contains('_otwarchive_session');
      if (!hasSession) {
        // AO3 may still be setting the cookie; try once more, then stop.
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final List<WebViewCookie> again = await WebViewCookieManager()
            .getCookies(domain: Uri.parse('https://${SignInScreen.ao3Host}'));
        final String second = again
            .where((WebViewCookie c) => c.value.trim().isNotEmpty)
            .map((WebViewCookie c) => '${c.name}=${c.value}')
            .join('; ');
        if (!second.contains('_otwarchive_session')) {
          _checking = false;
          return;
        }
        await _save(second);
        return;
      }
      await _save(header);
    } on Object catch (error) {
      _checking = false;
      if (!mounted) {
        return;
      }
      setState(() {});
      _finishFail(tr('screen.auth.sign.in.screen.the_ao3_session_could_not_be',
          <String, String>{'value1': '$error'}));
    }
  }

  Future<void> _save(String cookie) async {
    String? username;
    try {
      final Object raw = await _controller.runJavaScriptReturningResult(
        '(document.querySelector("#greeting a")||{}).textContent||""',
      );
      username = _cleanName(raw);
    } on Object {
      username = null;
    }
    final Ao3Session session = Ao3Session(
      cookie: cookie,
      username: username,
      savedAt: DateTime.now(),
    );
    try {
      await widget.store.save(session);
    } on Object catch (error) {
      _finishFail(tr(
          'screen.auth.sign.in.screen.the_session_could_not_be_saved',
          <String, String>{'value1': '$error'}));
      return;
    }
    _finish(Ao3SignInResult.signedIn(session));
  }

  static String? _cleanName(Object? raw) {
    if (raw is! String) {
      return null;
    }
    final String text = raw.replaceAll('"', '').trim();
    if (text.isEmpty || text.toLowerCase() == 'null') {
      return null;
    }
    return text;
  }

  void _finish(Ao3SignInResult result) {
    if (_finished) {
      return;
    }
    _finished = true;
    widget.onClose(result);
  }

  void _finishFail(String problem) {
    _finish(Ao3SignInResult.failed(problem));
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}

/// Windows: WebView2 through webview_windows.
class _WindowsSignIn extends StatefulWidget {
  const _WindowsSignIn({required this.store, required this.onClose});

  final SessionStore store;
  final ValueChanged<Ao3SignInResult?> onClose;

  @override
  State<_WindowsSignIn> createState() => _WindowsSignInState();
}

class _WindowsSignInState extends State<_WindowsSignIn> {
  final WebviewController _controller = WebviewController();
  bool _ready = false;
  bool _finished = false;
  String? _problem;
  String _lastUrl = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await _controller.initialize();
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _problem = tr(
          'screen.common.ao3.browser.the_built_in_browser_is_not',
          <String, String>{'value1': '$error'}));
      return;
    }
    if (!mounted) {
      return;
    }
    _controller.url.listen((String url) {
      _lastUrl = url;
    });
    _controller.loadingState.listen((LoadingState state) {
      if (state == LoadingState.navigationCompleted) {
        _maybeFinish();
      }
    });
    await _controller.loadUrl(SignInScreen.loginUrl);
    if (mounted) {
      setState(() => _ready = true);
    }
  }

  /// Windows: AO3's session cookie is hidden from scripts, so the app can only
  /// confirm the sign-in here. The cookie itself is not readable with this
  /// browser control.
  Future<void> _maybeFinish() async {
    if (_finished) {
      return;
    }
    final Uri? uri = Uri.tryParse(_lastUrl);
    if (uri == null || !uri.host.endsWith(SignInScreen.ao3Host)) {
      return;
    }
    if (uri.path.startsWith('/users/login')) {
      return;
    }
    String? cookie;
    try {
      final Object? raw = await _controller.executeScript('document.cookie');
      if (raw is String && raw.contains('_otwarchive_session')) {
        cookie = raw.trim();
      }
    } on Object {
      cookie = null;
    }
    String? username;
    try {
      final Object? name = await _controller.executeScript(
          '(document.querySelector("#greeting a")||{}).textContent||""');
      if (name is String && name.trim().isNotEmpty) {
        username = name.replaceAll('"', '').trim();
      }
    } on Object {
      username = null;
    }
    if (cookie != null) {
      final Ao3Session session = Ao3Session(
        cookie: cookie,
        username: username,
        savedAt: DateTime.now(),
      );
      try {
        await widget.store.save(session);
      } on Object catch (error) {
        _finish(Ao3SignInResult.failed(tr(
            'screen.auth.sign.in.screen.the_session_could_not_be_saved',
            <String, String>{'value1': '$error'})));
        return;
      }
      _finish(Ao3SignInResult.signedIn(session));
      return;
    }
    _finish(Ao3SignInResult.signedInWithoutSession(
      username ?? 'unknown',
      tr('screen.auth.sign.in.screen.windows_cannot_read_the_ao3_session'),
    ));
  }

  void _finish(Ao3SignInResult result) {
    if (_finished) {
      return;
    }
    _finished = true;
    widget.onClose(result);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_problem != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.error_outline, size: 40),
              const SizedBox(height: 12),
              Text(_problem!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => widget.onClose(null),
                child: Text(tr('common.close')),
              ),
            ],
          ),
        ),
      );
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: <Widget>[
        Expanded(child: Webview(_controller)),
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  onPressed: _maybeFinish,
                  child: Text(tr('screen.auth.sign.in.screen.have_signed_in')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
