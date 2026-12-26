/// The Browser check screen: tells a person in plain words whether the
/// built-in AO3 browser can work, and offers a fix where one is possible.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/ao3/ao3_urls.dart';
import '../../core/errors/plain_problem.dart';
import '../common/android_ao3_browser.dart';
import '../common/ao3_browser.dart';
import '../common/ao3_browser_controls.dart';

/// What kind of fix the screen can offer.
enum BrowserFix { none, resetData, getWebView2 }

/// The result of one browser check.
class BrowserCheckReport {
  const BrowserCheckReport({
    this.runtime,
    this.runtimeError,
    this.javaScriptWorks = false,
    this.cookiesWork = false,
    this.storageWorks = false,
    this.ao3Loaded = false,
    this.detail,
    this.fix = BrowserFix.none,
  });

  final String? runtime;
  final String? runtimeError;
  final bool javaScriptWorks;
  final bool cookiesWork;
  final bool storageWorks;
  final bool ao3Loaded;
  final String? detail;
  final BrowserFix fix;

  bool get allGood =>
      runtime != null &&
      javaScriptWorks &&
      cookiesWork &&
      storageWorks &&
      ao3Loaded &&
      fix == BrowserFix.none;
}

/// Clears the shared browser's cookies and storage. Never touches the library.
Future<bool> resetSharedBrowserData() async {
  if (Platform.isWindows) {
    return Ao3Browser.instance.resetBrowserData();
  }
  if (Platform.isAndroid) {
    return AndroidAo3Browser.instance.resetBrowserData();
  }
  return false;
}

/// Runs a real check in the one shared browser.
Future<BrowserCheckReport> runSharedBrowserCheck() async {
  if (Platform.isWindows) {
    final Ao3Browser browser = Ao3Browser.instance;
    final String? version = await Ao3Browser.runtimeVersion();
    if (version == null || version.trim().isEmpty) {
      return const BrowserCheckReport(
        runtimeError: 'The Microsoft WebView2 runtime is not installed, or '
            'Windows cannot open it.',
        fix: BrowserFix.getWebView2,
      );
    }
    final bool started = await browser.ensureStarted();
    if (!started) {
      return BrowserCheckReport(
        runtime: version,
        detail: browser.unavailableReason,
        fix: BrowserFix.resetData,
      );
    }
    final String? js = await browser.runScript(
      '(function () { try { return String(2 + 2); } catch (e) { return "no"; } })()',
    );
    final String? cookies = await browser.runScript(
      'navigator.cookieEnabled ? "yes" : "no"',
    );
    final String? storage = await browser.runScript(
      '(function () { try { localStorage.setItem("__ft", "1"); '
      'localStorage.removeItem("__ft"); return "ok"; } '
      'catch (e) { return "no"; } })()',
    );
    final bool jsOk = (js ?? '').replaceAll('"', '').trim() == '4';
    final bool cookiesOk = (cookies ?? '').replaceAll('"', '').trim() == 'yes';
    final bool storageOk = (storage ?? '').replaceAll('"', '').trim() == 'ok';
    final bool ao3 = browser.showsPage &&
        Ao3Urls.isAo3Url(browser.currentUrl) &&
        browser.currentUrl.trim().isNotEmpty;
    return BrowserCheckReport(
      runtime: version,
      javaScriptWorks: jsOk,
      cookiesWork: cookiesOk,
      storageWorks: storageOk,
      ao3Loaded: ao3,
      detail: browser.unavailableReason,
      fix: (!jsOk || !cookiesOk || !storageOk || !ao3)
          ? BrowserFix.resetData
          : BrowserFix.none,
    );
  }
  if (Platform.isAndroid) {
    final AndroidAo3Browser browser = AndroidAo3Browser.instance;
    final bool started = await browser.ensureStarted();
    final String? agent =
        started ? await browser.runScript('navigator.userAgent') : null;
    final RegExpMatch? versionMatch = agent == null
        ? null
        : RegExp(r'(?:Chrome|Version)/([\d.]+)').firstMatch(agent);
    final String runtime = versionMatch == null
        ? (agent ?? 'Unknown')
        : 'Android WebView (Chrome ${versionMatch.group(1)})';
    if (!started) {
      return BrowserCheckReport(
        runtime: runtime,
        runtimeError: 'Android WebView could not open AO3.',
        detail: browser.unavailableReason,
        fix: BrowserFix.resetData,
      );
    }
    final String? js = await browser.runScript(
      '(function () { try { return String(2 + 2); } catch (e) { return "no"; } })()',
    );
    final String? cookies = await browser.runScript(
      'navigator.cookieEnabled ? "yes" : "no"',
    );
    final String? storage = await browser.runScript(
      '(function () { try { localStorage.setItem("__ft", "1"); '
      'localStorage.removeItem("__ft"); return "ok"; } '
      'catch (e) { return "no"; } })()',
    );
    final bool jsOk = (js ?? '').replaceAll('"', '').trim() == '4';
    final bool cookiesOk = (cookies ?? '').replaceAll('"', '').trim() == 'yes';
    final bool storageOk = (storage ?? '').replaceAll('"', '').trim() == 'ok';
    final bool ao3 = browser.showsPage && Ao3Urls.isAo3Url(browser.currentUrl);
    return BrowserCheckReport(
      runtime: runtime,
      javaScriptWorks: jsOk,
      cookiesWork: cookiesOk,
      storageWorks: storageOk,
      ao3Loaded: ao3,
      detail: browser.unavailableReason,
      fix: (!jsOk || !cookiesOk || !storageOk || !ao3)
          ? BrowserFix.resetData
          : BrowserFix.none,
    );
  }
  return const BrowserCheckReport(
    runtimeError: 'This build has no built-in browser on this computer.',
  );
}

/// Shows the runtime version, JavaScript, cookies, storage and AO3 load.
class BrowserCheckScreen extends StatefulWidget {
  const BrowserCheckScreen({super.key, this.check, this.onReset});

  /// A test passes a fake check. The app uses the shared browser.
  final Future<BrowserCheckReport> Function()? check;

  /// A test passes a fake reset.
  final Future<bool> Function()? onReset;

  @override
  State<BrowserCheckScreen> createState() => _BrowserCheckScreenState();
}

class _BrowserCheckScreenState extends State<BrowserCheckScreen> {
  BrowserCheckReport? _report;
  bool _busy = false;
  String? _message;
  bool _messageOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final BrowserCheckReport report =
          await (widget.check ?? runSharedBrowserCheck)();
      if (!mounted) {
        return;
      }
      setState(() => _report = report);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _messageOk = false;
          _message = 'The check could not finish. '
              '${describeProblem(error).whatIsSafe} '
              '${describeProblem(error).whatToTry}';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _fix(BrowserCheckReport report) async {
    if (_busy) {
      return;
    }
    if (report.fix == BrowserFix.getWebView2) {
      await askOpenExternal(
        context,
        'https://go.microsoft.com/fwlink/p/?LinkId=2124703',
      );
      return;
    }
    if (report.fix != BrowserFix.resetData) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final bool ok = await (widget.onReset ?? resetSharedBrowserData)();
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _messageOk = ok;
      _message = ok
          ? 'Browser data was cleared. Check again now.'
          : 'Browser data could not be cleared. Open Fic Tracker again.';
    });
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BrowserCheckReport? report = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('Browser check')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            'This checks the browser that Fic Tracker uses for AO3. It does '
            'not change your library.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _message!,
              key: const ValueKey<String>('browser-check-message'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: _messageOk ? null : theme.colorScheme.error,
              ),
            ),
          ],
          if (report != null) ...<Widget>[
            const SizedBox(height: 12),
            _ResultCard(
              icon: report.runtime != null
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              title: 'Browser engine',
              value: report.runtime ?? report.runtimeError ?? 'Not found',
              ok: report.runtime != null,
            ),
            _ResultCard(
              icon: report.javaScriptWorks
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              title: 'JavaScript',
              value: report.javaScriptWorks
                  ? 'Works. AO3 pages can run their scripts.'
                  : 'Does not work. AO3 pages may stay blank.',
              ok: report.javaScriptWorks,
            ),
            _ResultCard(
              icon: report.cookiesWork
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              title: 'Cookies',
              value: report.cookiesWork
                  ? 'On. Sign-in can be kept.'
                  : 'Off. Sign-in will not last.',
              ok: report.cookiesWork,
            ),
            _ResultCard(
              icon: report.storageWorks
                  ? Icons.check_circle_outline
                  : Icons.warning_amber_outlined,
              title: 'Page storage',
              value: report.storageWorks
                  ? 'Works.'
                  : 'Not available. Some pages may load slower.',
              ok: report.storageWorks,
            ),
            _ResultCard(
              icon: report.ao3Loaded
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              title: 'AO3 page',
              value: report.ao3Loaded
                  ? 'Loaded in the built-in browser.'
                  : 'Did not load. Check the internet connection or reset '
                      'browser data.',
              ok: report.ao3Loaded,
            ),
            if (report.detail != null && report.detail!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                report.detail!,
                key: const ValueKey<String>('browser-check-detail'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              report.allGood
                  ? 'Everything looks good.'
                  : 'Something needs attention. Try the fix below.',
              key: const ValueKey<String>('browser-check-summary'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (report.fix != BrowserFix.none)
                  FilledButton.icon(
                    key: const ValueKey<String>('browser-check-fix'),
                    onPressed: _busy ? null : () => _fix(report),
                    icon: Icon(
                      report.fix == BrowserFix.getWebView2
                          ? Icons.download
                          : Icons.cleaning_services_outlined,
                      size: 18,
                    ),
                    label: Text(
                      report.fix == BrowserFix.getWebView2
                          ? 'Get Microsoft WebView2'
                          : 'Reset browser data and try again',
                    ),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('browser-check-again'),
                  onPressed: _busy ? null : _run,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Check again'),
                ),
              ],
            ),
          ] else if (!_busy && _message == null) ...<Widget>[
            const SizedBox(height: 12),
            const Text('The check has not run yet.'),
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.ok,
  });

  final IconData icon;
  final String title;
  final String value;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon,
            color: ok ? theme.colorScheme.primary : theme.colorScheme.error),
        title: Text(title, style: theme.textTheme.titleSmall),
        subtitle: Text(value),
      ),
    );
  }
}
