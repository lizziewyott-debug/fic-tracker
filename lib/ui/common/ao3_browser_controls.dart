/// Shared controls for the one AO3 browser.
///
/// The toolbar sits above the page. It shows Back, Forward, Reload, Stop,
/// Home, an address display, Save this page, and Open in my regular browser.
/// It uses the same browser engine as sign-in and automatic import, so the
/// sign-in stays and no second browser is made.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../settings/page_import_browser.dart';

/// Asks before a link to another website leaves AO3.
Future<void> askOpenExternal(BuildContext context, String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return;
  }
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Open this link outside AO3?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'This link goes to another website. It will open in your regular '
            'browser, not in Fic Tracker.',
          ),
          const SizedBox(height: 10),
          SelectableText(url),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Stay here'),
        ),
        FilledButton(
          key: const ValueKey<String>('open-external-link'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Open in my browser'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) {
    return;
  }
  final bool opened = await openInRegularBrowser(url);
  if (!opened && context.mounted) {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'The link was copied. Paste it into your regular browser.',
          ),
        ),
      );
    }
  }
}

/// Opens a web address in the computer's own browser.
///
/// Windows has a built-in handler. Android has no dependency for this in the
/// project, so the caller copies the link and tells the person to paste it.
Future<bool> openInRegularBrowser(String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return false;
  }
  if (Platform.isWindows) {
    try {
      await Process.start(
        'rundll32',
        <String>['url.dll,FileProtocolHandler', url],
        mode: ProcessStartMode.detached,
      );
      return true;
    } on Object {
      return false;
    }
  }
  return false;
}

/// Shows the warning and then saves the page. Returns the saved path or null.
Future<String?> confirmAndSavePage(
  BuildContext context,
  PageImportBrowser browser, {
  Directory? folder,
}) async {
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Save this page?'),
      content: const Text(
        'This saves the page as an HTML file on this device. The file contains '
        'your private bookmarks, notes and tags. Keep it private. It is not '
        'uploaded anywhere.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('save-page-yes'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Save on this device'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) {
    return null;
  }
  final String? path = await browser.savePage(folder: folder);
  if (!context.mounted) {
    return path;
  }
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        path == null ? 'The page could not be saved.' : 'Page saved to $path',
      ),
    ),
  );
  return path;
}

/// The browser bar at the top of the AO3 browser.
class Ao3BrowserToolbar extends StatefulWidget {
  const Ao3BrowserToolbar({
    super.key,
    required this.browser,
    this.username,
    this.onManualNavigation,
    this.saveFolder,
    this.showHome = true,
  });

  final PageImportBrowser browser;

  /// My AO3 name for Home. Null opens AO3's home page.
  final String? username;

  /// Called before a person moves by hand (Back, Forward, Home).
  final Future<void> Function()? onManualNavigation;

  /// A test gives a temporary folder for Save this page.
  final Directory? saveFolder;

  /// False when the browser is not for bookmarks.
  final bool showHome;

  @override
  State<Ao3BrowserToolbar> createState() => _Ao3BrowserToolbarState();
}

class _Ao3BrowserToolbarState extends State<Ao3BrowserToolbar> {
  Timer? _timer;
  String _address = '';
  bool _back = false;
  bool _forward = false;
  bool _busy = false;
  bool _handlingExternal = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 300),
      (Timer _) => _refresh(),
    );
    widget.browser.changes?.addListener(_refresh);
    widget.browser.externalRequest?.addListener(_externalChanged);
    _refresh();
  }

  @override
  void didUpdateWidget(Ao3BrowserToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.browser != widget.browser) {
      oldWidget.browser.changes?.removeListener(_refresh);
      oldWidget.browser.externalRequest?.removeListener(_externalChanged);
      widget.browser.changes?.addListener(_refresh);
      widget.browser.externalRequest?.addListener(_externalChanged);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.browser.changes?.removeListener(_refresh);
    widget.browser.externalRequest?.removeListener(_externalChanged);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) {
      return;
    }
    final bool back = await widget.browser.canGoBack();
    final bool forward = await widget.browser.canGoForward();
    final String address = await widget.browser.currentAddress();
    if (!mounted) {
      return;
    }
    if (back != _back || forward != _forward || address != _address) {
      setState(() {
        _back = back;
        _forward = forward;
        _address = address;
      });
    }
  }

  Future<void> _externalChanged() async {
    final String? url = widget.browser.externalRequest?.value;
    if (url == null || url.isEmpty || _handlingExternal || !mounted) {
      return;
    }
    _handlingExternal = true;
    widget.browser.clearExternalRequest();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) {
      _handlingExternal = false;
      return;
    }
    await askOpenExternal(context, url);
    _handlingExternal = false;
    await _refresh();
  }

  Future<void> _run(Future<void> Function() action,
      {bool manual = false}) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (manual) {
        await widget.onManualNavigation?.call();
      }
      if (!mounted) {
        return;
      }
      await action();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool canBack = _back && !_busy;
    final bool canForward = _forward && !_busy;
    return Semantics(
      container: true,
      label: 'AO3 browser controls',
      child: Material(
        key: const ValueKey<String>('ao3-browser-toolbar'),
        color: theme.colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton(
                    key: const ValueKey<String>('browser-back'),
                    tooltip: 'Back',
                    onPressed: canBack
                        ? () => _run(widget.browser.back, manual: true)
                        : null,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  IconButton(
                    key: const ValueKey<String>('browser-forward'),
                    tooltip: 'Forward',
                    onPressed: canForward
                        ? () => _run(widget.browser.forward, manual: true)
                        : null,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                  IconButton(
                    key: const ValueKey<String>('browser-reload'),
                    tooltip: 'Reload',
                    onPressed: _busy ? null : () => _run(widget.browser.reload),
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    key: const ValueKey<String>('browser-stop'),
                    tooltip: 'Stop',
                    onPressed: _busy ? null : () => _run(widget.browser.stop),
                    icon: const Icon(Icons.stop),
                  ),
                  if (widget.showHome)
                    IconButton(
                      key: const ValueKey<String>('browser-home'),
                      tooltip: 'My bookmarks',
                      onPressed: _busy
                          ? null
                          : () => _run(
                                () => widget.browser.home(widget.username),
                                manual: true,
                              ),
                      icon: const Icon(Icons.home_outlined),
                    ),
                  IconButton(
                    key: const ValueKey<String>('browser-save-page'),
                    tooltip: 'Save this page',
                    onPressed: _busy
                        ? null
                        : () => confirmAndSavePage(
                              context,
                              widget.browser,
                              folder: widget.saveFolder,
                            ),
                    icon: const Icon(Icons.save_alt),
                  ),
                  IconButton(
                    key: const ValueKey<String>('browser-open-external'),
                    tooltip: 'Open in my regular browser',
                    onPressed: _address.isEmpty
                        ? null
                        : () => askOpenExternal(context, _address),
                    icon: const Icon(Icons.open_in_browser),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.lock_outline,
                        size: 14, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Tooltip(
                        message: _address,
                        child: Text(
                          _address.isEmpty ? 'No page open' : _address,
                          key: const ValueKey<String>('browser-address'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          semanticsLabel: 'Address: $_address',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
