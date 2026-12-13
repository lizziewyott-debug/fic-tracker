/// Safe mode: start the app with the parts that work on their own switched off.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/safety/safe_mode.dart';
import 'backup_screen.dart';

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
      appBar: AppBar(title: const Text('Safe mode')),
      body: on == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                const Text(
                  'Safe mode opens the app with syncing, background tasks, '
                  'automatic downloads and add-ons off. Reading, notes and '
                  'restoring a backup still work, so a problem can be fixed '
                  'without the app changing anything underneath.',
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey<String>('safe-mode-switch'),
                  contentPadding: EdgeInsets.zero,
                  value: on,
                  title: const Text('Open in safe mode'),
                  subtitle: const Text(
                    'This takes effect the next time Fic Tracker opens. After '
                    'two starts that did not finish, the app offers safe mode '
                    'by itself.',
                  ),
                  onChanged: _set,
                ),
                if (_unfinished > 0) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _unfinished == 1
                        ? 'One start did not finish.'
                        : '$_unfinished starts in a row did not finish.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const Divider(height: 28),
                Text('Fix a problem from here',
                    style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                const Text(
                  'Restoring a backup does not need syncing or a network. The '
                  'current library is copied first, so a restore can be undone.',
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
                  label: const Text('Restore from a backup'),
                ),
                const Divider(height: 28),
                const Text(
                  'Leaving safe mode turns the switches back on. A sync may '
                  'then run at the next sign-in or at the next scheduled time.',
                ),
              ],
            ),
    );
  }
}
