/// The AO3 check: the built-in browser over the app, with a small bar.
///
/// The browser is not copied to a second window. It is the very engine the
/// reader uses, and it only changes size: a second copy would need a second
/// engine, and the check's cookie would not be shared with the reader.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/ao3_source_status.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/fetch/request_gate.dart';
import '../../core/i18n/strings.dart';
import '../settings/page_import_browser.dart';
import 'android_ao3_browser.dart';
import 'ao3_browser.dart';
import 'ao3_browser_controls.dart';

/// Opens and closes the check, and tells the shell when it is on.
class Ao3Check {
  Ao3Check._();

  /// True while the bar and the full-size AO3 browser are shown.
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(false);

  static Completer<void>? _closed;

  /// Makes the browser full size and waits until the person closes it.
  ///
  /// Nothing is loaded twice, and no cookie is copied: the browser was already
  /// in the widget tree, and it stays there.
  static Future<void> open() {
    if (visible.value) {
      return _closed?.future ?? Future<void>.value();
    }
    final Completer<void> done = Completer<void>();
    _closed = done;
    visible.value = true;
    return done.future;
  }

  /// Puts the browser back in its tiny corner and closes the bar.
  static void close() {
    if (!visible.value) {
      return;
    }
    visible.value = false;
    final Completer<void>? done = _closed;
    _closed = null;
    if (done != null && !done.isCompleted) {
      done.complete();
    }
  }
}

/// The visible AO3 browser, for the check.
///
/// A test gives a fake, so no real browser is needed.
class Ao3CheckBrowser {
  bool get supported => Ao3Browser.supported || AndroidAo3Browser.supported;

  Future<bool> show() {
    if (Ao3Browser.supported) {
      return Ao3Browser.instance.show();
    }
    if (AndroidAo3Browser.supported) {
      return AndroidAo3Browser.instance.show();
    }
    return Future<bool>.value(false);
  }

  /// True when the browser has a page. A blank area means it has none.
  bool get showsPage {
    if (Ao3Browser.supported) {
      return Ao3Browser.instance.showsPage;
    }
    if (AndroidAo3Browser.supported) {
      return AndroidAo3Browser.instance.showsPage;
    }
    return false;
  }

  void hide() {
    Ao3Browser.instance.hide();
    AndroidAo3Browser.instance.hide();
  }
}

/// The bar above the full-size browser, and the one request after the check.
///
/// It sits in the app's top layer, so it is above every screen, and the
/// browser below it is the one the reader uses.
class Ao3CheckBar extends StatefulWidget {
  const Ao3CheckBar({super.key, this.browser, this.source});

  final Ao3CheckBrowser? browser;

  /// A test gives a fake reader. The app uses the sync's own reader.
  final Ao3PageSource? source;

  @override
  State<Ao3CheckBar> createState() => _Ao3CheckBarState();
}

class _Ao3CheckBarState extends State<Ao3CheckBar> {
  late final Ao3CheckBrowser _browser = widget.browser ?? Ao3CheckBrowser();
  bool _opening = false;
  bool _busy = false;
  bool _toolbar = false;
  late final PageImportBrowser _importBrowser = createPageImportBrowser();
  String? _username;
  String? _message;
  bool _messageOk = true;

  @override
  void initState() {
    super.initState();
    Ao3Check.visible.addListener(_visibleChanged);
    if (Ao3Check.visible.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());
    }
  }

  @override
  void dispose() {
    Ao3Check.visible.removeListener(_visibleChanged);
    _browser.hide();
    super.dispose();
  }

  void _visibleChanged() {
    if (!mounted) {
      return;
    }
    if (!Ao3Check.visible.value) {
      // Closed: the browser goes back to its tiny corner.
      setState(() {
        _busy = false;
        _message = null;
      });
      _browser.hide();
      return;
    }
    setState(() {
      _message = null;
    });
    _open();
  }

  Future<void> _open() async {
    if (_opening) {
      return;
    }
    setState(() {
      _opening = true;
      _toolbar = _browser.supported;
    });
    bool opened = false;
    try {
      opened = await _browser.show();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _opening = false);
        _say(
          tr('screen.settings.ao3.check.the_browser_did_not_open',
              <String, String>{'value1': describeProblem(error).message}),
          ok: false,
        );
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _opening = false);
    if (!opened) {
      _say(tr('screen.settings.ao3.check.this_build_has_no_browser'),
          ok: false);
      return;
    }
    final String? name =
        await AppScope.of(context).syncService?.signedInUsername();
    if (mounted) {
      setState(() => _username = name);
    }
    // A page can fail to draw. After a moment, say so instead of leaving an
    // empty area with no explanation.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (mounted && !_browser.showsPage) {
      _say(tr('screen.settings.ao3.check.the_browser_did_not_draw'), ok: false);
    }
  }

  void _close() {
    _browser.hide();
    Ao3Check.close();
  }

  /// Ends the wait and makes one request, so the next sync is not held.
  Future<void> _retry() async {
    if (_busy) {
      return;
    }
    final Ao3PageSource? source =
        widget.source ?? AppScope.of(context).syncService?.source;
    if (source == null) {
      _say(tr('screen.settings.ao3.screen.sync_is_not_switched_on_in'),
          ok: false);
      return;
    }
    final String? username =
        await AppScope.of(context).syncService?.signedInUsername();
    if (username == null) {
      _say(tr('screen.settings.ao3.check.sign_in_in_the_window'), ok: false);
      return;
    }
    final RequestGate? gate = gateOf(source);
    gate?.tryNow();
    clearCachedPages(source);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await source.page(Ao3Urls.bookmarkPage(username, 1));
      _say(tr('screen.settings.ao3.check.ao3_answered_normally'));
    } on Ao3Challenge {
      _say(tr('screen.settings.ao3.check.ao3_still_asks_for_a_check'),
          ok: false);
    } on Ao3Blocked {
      _say(tr('screen.settings.ao3.check.ao3_refused_the_request'), ok: false);
    } on Ao3RateLimited {
      _say(tr('screen.settings.ao3.check.ao3_asked_the_app_to_slow_down'),
          ok: false);
    } on Ao3NeedsSignIn {
      _say(tr('screen.settings.ao3.check.sign_in_in_the_window'), ok: false);
    } on Ao3SessionLimit {
      _say(tr('screen.settings.ao3.screen.this_session_reached_its_limit'),
          ok: false);
    } on Ao3NetworkError catch (error) {
      _say(error.message, ok: false);
    } on Object catch (error) {
      _say(
        tr('screen.settings.ao3.check.the_check_stopped_value1',
            <String, String>{'value1': describeProblem(error).message}),
        ok: false,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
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

  @override
  Widget build(BuildContext context) {
    if (!Ao3Check.visible.value) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    // Only the bar takes touches. The rest of the screen is the browser.
    return Positioned.fill(
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Material(
              key: const ValueKey<String>('ao3-check-bar'),
              color: theme.colorScheme.surface,
              elevation: 8,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 6, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (_toolbar)
                      Ao3BrowserToolbar(
                        browser: _importBrowser,
                        username: _username,
                      ),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            tr('screen.settings.ao3.check.title'),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          key: const ValueKey<String>('ao3-check-close'),
                          tooltip: tr('common.close'),
                          onPressed: _close,
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        tr('screen.settings.ao3.check.finish_the_check'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (_message != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          _message!,
                          key: const ValueKey<String>('ao3-check-message'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _messageOk ? null : theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    if (_opening) ...<Widget>[
                      const SizedBox(height: 8),
                      const Padding(
                        padding: EdgeInsets.only(right: 10),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    ],
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const ValueKey<String>('ao3-check-done'),
                      onPressed: _busy ? null : _retry,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh, size: 18),
                      label:
                          Text(tr('screen.settings.ao3.check.done_try_again')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
