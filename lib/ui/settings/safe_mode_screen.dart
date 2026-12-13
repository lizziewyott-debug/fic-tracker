/// Safe mode: start the app with the parts that work on their own switched off.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/safety/safe_mode.dart';
import 'backup_screen.dart';
import '../../core/i18n/strings.dart';

class SafeModeScreen extends StatefulWidget {
  const SafeModeScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const SafeModeScreen()));

  @override
  State<SafeModeScreen> createState() => _SafeModeScreenState();
}

class _SafeModeScreenState extends State<SafeModeScreen> {
  bool? _on;
  int _unfinished = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_on == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final SafeModeStore store = SafeModeStore(rootFolder: scope.rootFolder);
    final bool on = await store.isOn();
    final int unfinished = await store.unfinishedStarts();
    if (!mounted) {
      return;
    }
    setState(() {
      _on = on;
      _unfinished = unfinished;
    });
  }

  Future<void> _set(bool value) async {
    final AppScope scope = AppScope.of(context);
    await SafeModeStore(rootFolder: scope.rootFolder).setOn(value);
    if (!mounted) {
      return;
    }
    setState(() => _on = value);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool? on = _on;
    return Scaffold(
      appBar:
          AppBar(title: Text(tr('screen.settings.safe.mode.screen.safe_mode'))),
      body: on == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                Text(
                  tr('screen.settings.safe.mode.screen.safe_mode_opens_the_app_with'),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey<String>('safe-mode-switch'),
                  contentPadding: EdgeInsets.zero,
                  value: on,
                  title: Text(
                      tr('screen.settings.safe.mode.screen.open_in_safe_mode')),
                  subtitle: Text(
                    tr('screen.settings.safe.mode.screen.this_takes_effect_the_next_time'),
                  ),
                  onChanged: _set,
                ),
                if (_unfinished > 0) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _unfinished == 1
                        ? tr(
                            'screen.settings.safe.mode.screen.one_start_did_not_finish')
                        : tr(
                            'screen.settings.safe.mode.screen.value1_starts_in_row_did_not',
                            <String, String>{'value1': '$_unfinished'}),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const Divider(height: 28),
                Text(
                    tr('screen.settings.safe.mode.screen.fix_problem_from_here'),
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(
                  tr('screen.settings.safe.mode.screen.restoring_backup_does_not_need_syncing'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey<String>('safe-mode-restore'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) => const BackupScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.restore, size: 18),
                  label: Text(tr(
                      'screen.settings.safe.mode.screen.restore_from_backup')),
                ),
                const Divider(height: 28),
                Text(
                  tr('screen.settings.safe.mode.screen.leaving_safe_mode_turns_the_switches'),
                ),
              ],
            ),
    );
  }
}
