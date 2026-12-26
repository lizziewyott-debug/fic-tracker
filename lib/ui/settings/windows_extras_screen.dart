/// The Windows extras: tray, start with Windows, and the quick-add hotkey.
///
/// All three are off until I turn one on. On Android they are saved but do
/// nothing, and the screen says so.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/windows/windows_extras.dart';
import '../../core/i18n/strings.dart';

class WindowsExtrasScreen extends StatefulWidget {
  const WindowsExtrasScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const WindowsExtrasScreen(),
    ));
  }

  @override
  State<WindowsExtrasScreen> createState() => _WindowsExtrasScreenState();
}

class _WindowsExtrasScreenState extends State<WindowsExtrasScreen> {
  WindowsExtras? _extras;
  final TextEditingController _hotkey = TextEditingController();
  String? _hotkeyProblem;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_extras != null) {
      return;
    }
    final WindowsExtras extras = WindowsExtras.shared ??
        WindowsExtras(settings: AppScope.of(context).settingsDao);
    _extras = extras;
    _hotkey.text = extras.values.combination;
    extras.addListener(_onChanged);
    extras.load();
  }

  @override
  void dispose() {
    _extras?.removeListener(_onChanged);
    _hotkey.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _change(Future<void> Function() work) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _saveHotkey() async {
    final WindowsExtras extras = _extras!;
    setState(() => _hotkeyProblem = null);
    final String? problem = await extras.setHotkey(
      on: extras.values.hotkey,
      combination: _hotkey.text,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _hotkeyProblem = problem;
      _hotkey.text = extras.values.combination;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppScope scope = AppScope.of(context);
    final WindowsExtras? extras = _extras;
    if (extras == null || !extras.isLoaded) {
      return Scaffold(
        appBar: AppBar(
            title: Text(
                tr('screen.settings.windows.extras.screen.windows_extras'))),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final WindowsExtraSettings values = extras.values;
    return Scaffold(
      appBar: AppBar(
          title:
              Text(tr('screen.settings.windows.extras.screen.windows_extras'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: <Widget>[
          Text(
            tr('screen.settings.windows.extras.screen.these_extras_work_on_windows_only'),
            style: theme.textTheme.bodyMedium,
          ),
          if (scope.portable) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey<String>('windows-portable-note'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                tr('windows.extras.portable.note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
          if (!extras.isWindows) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey<String>('windows-not-on-windows'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                tr('screen.settings.windows.extras.screen.this_device_is_not_running_windows'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          const SizedBox(height: 12),
          SwitchListTile(
            key: const ValueKey<String>('windows-tray'),
            contentPadding: EdgeInsets.zero,
            value: values.tray,
            onChanged: _busy
                ? null
                : (bool on) => _change(() => extras.setTray(on: on)),
            title: Text(tr(
                'screen.settings.windows.extras.screen.minimise_to_the_system_tray')),
            subtitle: const Text(
              'The close button hides the window. Fic Tracker stays in the notification area. Quit from the tray menu to stop it.',
            ),
          ),
          SwitchListTile(
            key: const ValueKey<String>('windows-start'),
            contentPadding: EdgeInsets.zero,
            value: values.startWithWindows,
            onChanged: _busy || !extras.canStartWithWindows
                ? null
                : (bool on) =>
                    _change(() => extras.setStartWithWindows(on: on)),
            title: Text(
                tr('screen.settings.windows.extras.screen.start_with_windows')),
            subtitle: Text(
              extras.portable
                  ? tr('windows.extras.portable.start_note')
                  : tr(
                      'screen.settings.windows.extras.screen.windows_opens_fic_tracker_when_you'),
            ),
          ),
          SwitchListTile(
            key: const ValueKey<String>('windows-hotkey'),
            contentPadding: EdgeInsets.zero,
            value: values.hotkey,
            onChanged: _busy
                ? null
                : (bool on) => _change(
                      () => extras.setHotkey(
                        on: on,
                        combination: _hotkey.text,
                      ),
                    ),
            title: Text(
                tr('screen.settings.windows.extras.screen.quick_add_hotkey')),
            subtitle: Text(
              values.hotkey
                  ? tr(
                      'screen.settings.windows.extras.screen.press_value1_to_add_fic_by',
                      <String, String>{
                          'value1': values.combination
                        })
                  : tr(
                      'screen.settings.windows.extras.screen.key_combination_that_opens_the_add'),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey<String>('windows-hotkey-field'),
            controller: _hotkey,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: tr('screen.settings.windows.extras.screen.hotkey'),
              hintText: WindowsExtraSettings.defaultCombination,
              helperText: tr(
                  'screen.settings.windows.extras.screen.one_of_ctrl_alt_or_win'),
              errorText: _hotkeyProblem,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (String _) => _saveHotkey(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonal(
              key: const ValueKey<String>('windows-hotkey-save'),
              onPressed: _busy ? null : _saveHotkey,
              child: Text(
                  tr('screen.settings.windows.extras.screen.use_this_hotkey')),
            ),
          ),
          if (extras.problem != null) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              key: const ValueKey<String>('windows-problem'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      extras.problem!,
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            tr('screen.settings.windows.extras.screen.quick_add_hotkey_works_while_fic'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
