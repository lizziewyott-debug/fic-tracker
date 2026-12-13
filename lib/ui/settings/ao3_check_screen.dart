/// A screen that shows the AO3 browser, so a person can finish a check.
///
/// It shows the very browser the reader uses, not a second one: the check's
/// cookie is then already there when the app reads again. When the bookmarks
/// appear, "Done, try again" ends the wait and makes one request.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/ao3_urls.dart';
import '../../core/ao3/fetch/ao3_source_status.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/ao3/fetch/request_gate.dart';
import '../../core/i18n/strings.dart';
import '../common/android_ao3_browser.dart';
import '../common/ao3_browser.dart';

/// The visible AO3 browser for the check screen.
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

  Widget view() {
    if (Ao3Browser.supported) {
      return Ao3Browser.instance.buildFullView();
    }
    if (AndroidAo3Browser.supported) {
      return AndroidAo3Browser.instance.buildFullView();
    }
    return const SizedBox.shrink();
  }

  void hide() {
    Ao3Browser.instance.hide();
    AndroidAo3Browser.instance.hide();
  }
}

class Ao3CheckScreen extends StatefulWidget {
  const Ao3CheckScreen({super.key, this.browser, this.source});

  final Ao3CheckBrowser? browser;

  /// A test gives a fake reader. The app uses the sync's own reader.
  final Ao3PageSource? source;

  static Future<void> open(BuildContext context, {Ao3CheckBrowser? browser}) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => Ao3CheckScreen(browser: browser),
      ),
    );
  }

  @override
  State<Ao3CheckScreen> createState() => _Ao3CheckScreenState();
}

class _Ao3CheckScreenState extends State<Ao3CheckScreen> {
  late final Ao3CheckBrowser _browser = widget.browser ?? Ao3CheckBrowser();
  bool _opening = true;
  bool _busy = false;
  String? _message;
  bool _messageOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    _browser.hide();
    super.dispose();
  }

  Future<void> _open() async {
    bool opened = false;
    try {
      opened = await _browser.show();
    } on Object catch (error) {
      if (mounted) {
        _say(
          tr('screen.settings.ao3.check.the_browser_did_not_open',
              <String, String>{'value1': '$error'}),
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
    }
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
    final RequestGate? gate = gateOf(source);
    gate?.tryNow();
    clearCachedPages(source);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await source.page(Ao3Urls.bookmarkPage(1));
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
            <String, String>{'value1': '$error'}),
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
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('screen.settings.ao3.check.title')),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        tr('screen.settings.ao3.check.finish_the_check'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (_message != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          _message!,
                          key: const ValueKey<String>('ao3-check-message'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _messageOk ? null : theme.colorScheme.error,
                          ),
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
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh, size: 18),
                        label: Text(
                            tr('screen.settings.ao3.check.done_try_again')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_opening) const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _browser.view()),
          ],
        ),
      ),
    );
  }
}
