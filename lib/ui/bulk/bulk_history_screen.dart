/// The last few batches I ran, newest first.
///
/// The list stays after I close the app. Undo works until I close it, because
/// the old values are held in memory only.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/library/bulk_actions.dart';

class BulkHistoryScreen extends StatefulWidget {
  const BulkHistoryScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const BulkHistoryScreen(),
        ),
      );

  @override
  State<BulkHistoryScreen> createState() => _BulkHistoryScreenState();
}

class _BulkHistoryScreenState extends State<BulkHistoryScreen> {
  List<BulkHistoryEntry> _entries = const <BulkHistoryEntry>[];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<BulkHistoryEntry> entries =
        await BulkHistory(scope.settingsDao).recent();
    if (!mounted) {
      return;
    }
    setState(() {
      _entries = entries;
      _loaded = true;
    });
  }

  Future<void> _clear() async {
    final AppScope scope = AppScope.of(context);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Clear the list?'),
        content: const Text(
          'This only clears this list of recent bulk actions. Your fics and '
          'their values do not change.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const ValueKey<String>('bulk-history-clear-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear the list'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    await BulkHistory(scope.settingsDao).clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DateFormat when = DateFormat.yMMMd().add_Hm();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recent bulk actions'),
        actions: <Widget>[
          if (_entries.isNotEmpty)
            IconButton(
              key: const ValueKey<String>('bulk-history-clear'),
              tooltip: 'Clear the list',
              onPressed: _clear,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No bulk actions yet.'),
                )
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: <Widget>[
                    Text(
                      'Undo works until you close the app. The list stays.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    for (final BulkHistoryEntry entry in _entries)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          key: ValueKey<String>(
                              'bulk-history-${entry.at.toIso8601String()}'),
                          leading: const Icon(Icons.history),
                          title: Text(entry.label),
                          subtitle: Text(
                            '${entry.count} ${entry.count == 1 ? 'fic' : 'fics'}'
                            ' · ${when.format(entry.at)}',
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
