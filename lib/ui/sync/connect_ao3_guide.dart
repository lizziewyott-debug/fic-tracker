/// First-time guide for connecting AO3: sign in, confirm the name, choose how
/// much to read, then start the first sync.
///
/// It makes no AO3 request of its own. Sign-in and the first sync use the
/// normal [SyncService] and page source, with the same limits and queue.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/auth/session.dart';
import '../../core/i18n/strings.dart';
import '../../core/sync/sync_service.dart';
import '../auth/sign_in_screen.dart';

/// What I chose in the guide. The Sync button starts the matching import.
class ConnectGuideResult {
  const ConnectGuideResult({required this.everything});

  /// True: all bookmarks and each fic's details. False: only bookmarks.
  final bool everything;
}

class ConnectAo3Guide extends StatefulWidget {
  const ConnectAo3Guide({
    super.key,
    this.signInOverride,
    this.serviceOverride,
  });

  /// Tests use this instead of opening the real sign-in screen.
  final Future<Ao3SignInResult?> Function(BuildContext context)? signInOverride;

  /// Tests can pass a service; the app uses the one in [AppScope].
  final SyncService? serviceOverride;

  @override
  State<ConnectAo3Guide> createState() => _ConnectAo3GuideState();
}

class _ConnectAo3GuideState extends State<ConnectAo3Guide> {
  int _step = 0;
  bool _busy = false;
  bool _everything = true;
  bool _signedIn = false;
  bool _loaded = false;
  String? _foundName;
  String? _message;
  final TextEditingController _name = TextEditingController();

  SyncService? get _service =>
      widget.serviceOverride ??
      (mounted ? AppScope.of(context).syncService : null);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final SyncService? service = _service;
    bool signedIn = false;
    String? name;
    if (service != null) {
      try {
        signedIn = await service.isSignedIn();
        if (signedIn) {
          name = await service.signedInUsername();
        }
      } on Object {
        signedIn = false;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _signedIn = signedIn;
      _foundName = name;
      if (name != null && name.trim().isNotEmpty) {
        _name.text = name;
      }
      if (signedIn) {
        _step = 1;
      }
    });
  }

  Future<void> _signIn() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    Ao3SignInResult? result;
    if (widget.signInOverride != null) {
      result = await widget.signInOverride!(context);
    } else {
      final AppScope scope = AppScope.of(context);
      final SessionStore? store = scope.ao3SessionStore;
      if (store == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _message = tr('shell.sync.sign_in_unavailable');
          });
        }
        return;
      }
      result = await Navigator.of(context).push<Ao3SignInResult>(
        MaterialPageRoute<Ao3SignInResult>(
          builder: (BuildContext _) => SignInScreen(store: store),
        ),
      );
      if (result != null &&
          result.session == null &&
          result.username != null &&
          result.username!.trim().isNotEmpty) {
        await store.save(Ao3Session(
          cookie: 'built-in-browser',
          username: result.username!.trim(),
          savedAt: DateTime.now(),
          lastCheckedAt: DateTime.now(),
        ));
      }
    }
    if (!mounted) {
      return;
    }
    if (result == null) {
      setState(() => _busy = false);
      return;
    }
    if (result.problem != null &&
        result.session == null &&
        result.username == null) {
      setState(() {
        _busy = false;
        _message = result!.problem;
      });
      return;
    }
    await _load();
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      if (_signedIn) {
        _step = 1;
      } else if (result!.problem != null) {
        _message = result.problem;
      }
    });
  }

  Future<void> _confirmName() async {
    if (_busy) {
      return;
    }
    final String typed = _name.text.trim();
    if (typed.isEmpty) {
      setState(() => _message = tr('connect.guide.type_username'));
      return;
    }
    final bool sameAsFound = _foundName != null &&
        _foundName!.trim().toLowerCase() == typed.toLowerCase();
    if (sameAsFound) {
      setState(() {
        _message = null;
        _step = 2;
      });
      return;
    }
    final SyncService? service = _service;
    if (service == null) {
      setState(() => _message = tr('shell.sync.off'));
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final bool ok = await service.verifyAndSaveUsername(typed);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      if (ok) {
        _foundName = typed;
        _step = 2;
      } else {
        _message = tr('connect.guide.name_not_found');
      }
    });
  }

  void _finish() {
    Navigator.of(context).pop(ConnectGuideResult(everything: _everything));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('connect.guide.title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          LinearProgressIndicator(value: (_step + 1) / 3),
          const SizedBox(height: 16),
          if (_step == 0) ...<Widget>[
            Text(tr('connect.guide.sign_in_title'),
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(tr('connect.guide.sign_in_body')),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey<String>('guide-sign-in'),
              onPressed: _busy ? null : _signIn,
              icon: const Icon(Icons.login),
              label: Text(tr('connect.guide.sign_in_button')),
            ),
          ],
          if (_step == 1) ...<Widget>[
            Text(tr('connect.guide.name_title'),
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(_foundName == null
                ? tr('connect.guide.name_body_type')
                : tr('connect.guide.name_body_found')),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey<String>('guide-username'),
              controller: _name,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: tr('connect.guide.username_label'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey<String>('guide-username-continue'),
              onPressed: _busy ? null : _confirmName,
              child: Text(tr('connect.guide.continue')),
            ),
          ],
          if (_step == 2) ...<Widget>[
            Text(tr('connect.guide.choice_title'),
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(tr('connect.guide.choice_body')),
            const SizedBox(height: 8),
            RadioListTile<bool>(
              key: const ValueKey<String>('guide-choice-everything'),
              value: true,
              groupValue: _everything,
              onChanged: (bool? value) =>
                  setState(() => _everything = value ?? true),
              title: Text(tr('connect.guide.everything')),
              subtitle: Text(tr('connect.guide.everything_help')),
            ),
            RadioListTile<bool>(
              key: const ValueKey<String>('guide-choice-bookmarks'),
              value: false,
              groupValue: _everything,
              onChanged: (bool? value) =>
                  setState(() => _everything = value ?? false),
              title: Text(tr('connect.guide.only_bookmarks')),
              subtitle: Text(tr('connect.guide.only_bookmarks_help')),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey<String>('guide-start-sync'),
              onPressed: _finish,
              icon: const Icon(Icons.sync),
              label: Text(tr('connect.guide.start_sync')),
            ),
          ],
          if (_message != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              _message!,
              key: const ValueKey<String>('guide-message'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
