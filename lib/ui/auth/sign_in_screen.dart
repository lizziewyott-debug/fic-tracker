/// The AO3 sign-in flow.
///
/// The app shows AO3's own login page in the app's ONE shared browser. You
/// type your name and password there, so Fic Tracker never sees or saves your
/// password. When AO3 accepts the sign-in, the app reads your AO3 user name
/// from the page and keeps the browser session. No second browser is made.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/ao3/fetch/webview_page_source.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/strings.dart';
import '../common/android_ao3_browser.dart';
import '../common/ao3_browser.dart';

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
  const Ao3SignInResult.signedInWithoutSession(
      String this.username, String this.problem)
      : session = null;

  final Ao3Session? session;
  final String? username;
  final String? problem;

  bool get isSuccess => session != null;
}

/// Runs one sign-in in the shared browser. The overlay bar calls [checkNow]
/// and [cancel]; the SignInScreen waits for the answer.
class SignInFlow {
  SignInFlow._();

  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);
  static final ValueNotifier<String?> message = ValueNotifier<String?>(null);

  static Completer<Ao3SignInResult?>? _done;
  static SessionStore? _store;
  static Timer? _poll;
  static bool _checking = false;

  /// True when the shared browser is the Windows WebView2 engine.
  static bool get _windows => Platform.isWindows;
  static bool get _android => Platform.isAndroid;

  static Future<Ao3SignInResult?> start(SessionStore store) {
    _poll?.cancel();
    _poll = null;
    _checking = false;
    _store = store;
    message.value = null;
    final Completer<Ao3SignInResult?> done = Completer<Ao3SignInResult?>();
    _done = done;
    active.value = true;
    unawaited(_begin());
    return done.future;
  }

  static Future<void> _begin() async {
    if (_windows) {
      final Ao3Browser browser = Ao3Browser.instance;
      final bool shown = await browser.show();
      if (!shown) {
        _finish(Ao3SignInResult.failed(
          browser.unavailableReason ??
              tr('screen.common.ao3.browser.the_built_in_browser_is_not',
                  <String, String>{'value1': 'WebView2'}),
        ));
        return;
      }
      await browser.openLogin();
    } else if (_android) {
      final AndroidAo3Browser browser = AndroidAo3Browser.instance;
      final bool shown = await browser.show();
      if (!shown) {
        _finish(Ao3SignInResult.failed(
          browser.unavailableReason ??
              tr('screen.common.ao3.browser.the_built_in_browser_is_not',
                  <String, String>{'value1': 'Android WebView'}),
        ));
        return;
      }
      await browser.openPage(Uri.parse(SignInScreen.loginUrl));
    } else {
      _finish(Ao3SignInResult.failed(
        tr('screen.auth.sign.in.screen.the_sign_in_window_works_on'),
      ));
      return;
    }
    if (!active.value) {
      return;
    }
    _poll = Timer.periodic(
      const Duration(milliseconds: 900),
      (Timer _) => unawaited(checkNow(auto: true)),
    );
  }

  /// Reads the signed-in name from the page and saves the session.
  static Future<void> checkNow({bool auto = false}) async {
    if (_checking || !active.value) {
      return;
    }
    _checking = true;
    try {
      String? name;
      String? cookie;
      if (_windows) {
        name = await Ao3Browser.instance.signedInName();
        if (name != null) {
          cookie = await Ao3Browser.instance.sessionCookie() ??
              Ao3BrowserSessionStore.marker;
        }
      } else if (_android) {
        name = await AndroidAo3Browser.instance.signedInName();
        cookie = await AndroidAo3Browser.instance.sessionCookie();
        if (auto && (name == null || cookie == null)) {
          // AO3 may still be setting the cookie. Look again next tick.
          return;
        }
      }
      if (name == null || name.trim().isEmpty) {
        if (!auto) {
          message.value =
              'AO3 does not show a signed-in name yet. Finish signing in on '
              'the page, then press "I have signed in".';
        }
        return;
      }
      if (cookie == null || cookie.trim().isEmpty) {
        if (!auto) {
          message.value =
              'AO3 has not finished the sign-in yet. If the page shows you '
              'are signed in, press the button once more.';
        }
        return;
      }
      final Ao3Session session = Ao3Session(
        cookie: cookie,
        username: name.trim(),
        savedAt: DateTime.now(),
      );
      final SessionStore? store = _store;
      if (store != null) {
        try {
          await store.save(session);
        } on Object catch (error) {
          _finish(Ao3SignInResult.failed(tr(
              'screen.auth.sign.in.screen.the_session_could_not_be_saved',
              <String, String>{'value1': describeProblem(error).message})));
          return;
        }
      }
      _finish(Ao3SignInResult.signedIn(session));
    } on Object catch (error) {
      if (!auto) {
        message.value = 'The sign-in could not be read. '
            '${describeProblem(error).whatIsSafe} '
            '${describeProblem(error).whatToTry}';
      }
    } finally {
      _checking = false;
    }
  }

  /// Closes the sign-in without saving anything.
  static void cancel() {
    _finish(null);
  }

  static void _finish(Ao3SignInResult? result) {
    _poll?.cancel();
    _poll = null;
    if (_windows) {
      Ao3Browser.instance.hide();
    } else if (_android) {
      AndroidAo3Browser.instance.hide();
    }
    active.value = false;
    message.value = null;
    _store = null;
    final Completer<Ao3SignInResult?>? done = _done;
    _done = null;
    if (done != null && !done.isCompleted) {
      done.complete(result);
    }
  }
}

/// The sign-in page and the hand-over.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.store});

  /// Where the session is saved when AO3 accepts the sign-in.
  final SessionStore store;

  static const String loginUrl = 'https://archiveofourown.org/users/login';
  static const String ao3Host = 'archiveofourown.org';

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_started) {
      return;
    }
    _started = true;
    final Ao3SignInResult? result = await SignInFlow.start(widget.store);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          SignInFlow.cancel();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('screen.auth.sign.in.screen.sign_in_to_ao3')),
          leading: Semantics(
            button: true,
            label:
                tr('screen.auth.sign.in.screen.close_sign_in_without_saving'),
            child: IconButton(
              icon: const Icon(Icons.close),
              tooltip: tr('screen.auth.sign.in.screen.close_sign_in'),
              onPressed: SignInFlow.cancel,
            ),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              tr('screen.auth.sign.in.screen.type_your_ao3_name_and_password'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar above the shared browser while sign-in is open.
class Ao3SignInBar extends StatelessWidget {
  const Ao3SignInBar({super.key});

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: SignInFlow.active,
      builder: (BuildContext context, bool active, Widget? child) {
        if (!active) {
          return const SizedBox.shrink();
        }
        return Positioned.fill(
          child: SafeArea(
            minimum: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Material(
                  key: const ValueKey<String>('ao3-signin-bar'),
                  color: theme.colorScheme.surface,
                  elevation: 8,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 10, 12),
                    child: ValueListenableBuilder<String?>(
                      valueListenable: SignInFlow.message,
                      builder: (BuildContext context, String? message,
                          Widget? child) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    'Sign in to AO3',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                                const IconButton(
                                  key: ValueKey<String>('ao3-signin-close'),
                                  tooltip: 'Close sign-in',
                                  onPressed: SignInFlow.cancel,
                                  icon: Icon(Icons.close, size: 20),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                'Sign in on AO3\'s own page below. Fic Tracker '
                                'never sees your password. Your session stays '
                                'in this browser.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            if (message != null) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                message,
                                key: const ValueKey<String>(
                                    'ao3-signin-message'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              key: const ValueKey<String>('ao3-signin-check'),
                              onPressed: () => SignInFlow.checkNow(),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('I have signed in'),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
