/// The trash: fics that left every list but are still here.
///
/// Nothing is deleted. A bookmark stays on AO3, and a fic can come back with
/// "Put back" at any time.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/library_columns.dart';
import '../../core/models/work.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const TrashScreen(),
        ),
      );

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<Work> _fics = const <Work>[];
  bool _loaded = false;
  bool _busy = false;
  String? _note;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _load();
    }
  }

  BulkActions _actions() {
    final AppScope scope = AppScope.of(context);
    return BulkActions(
      database: scope.database,
      works: scope.workDao,
      settings: scope.settingsDao,
      columns: LibraryColumnStore(scope.settingsDao),
    );
  }

  Future<void> _load() async {
    final List<Work> fics = await _actions().trashed();
    if (!mounted) {
      return;
    }
    setState(() {
      _fics = fics;
      _loaded = true;
    });
  }

  Future<void> _restore(List<Work> fics) async {
    if (_busy || fics.isEmpty) {
      return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    final BulkActions actions = _actions();
    final BulkRun run = await actions.restoreFromTrash(fics);
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _note = '${run.count} ${run.count == 1 ? 'fic is' : 'fics are'} back.';
    });
    AppScope.of(context).libraryRevision.value++;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final DateFormat when = DateFormat.yMMMd().add_Hm();
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                Text(
                  'Nothing is deleted. A bookmark is never removed from AO3. '
                  'A fic here is out of every list until you put it back.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                if (_note != null) ...<Widget>[
                  Text(
                    _note!,
                    key: const ValueKey<String>('trash-note'),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: <Widget>[
                    FilledButton.icon(
                      key: const ValueKey<String>('trash-restore-all'),
                      onPressed:
                          _busy || _fics.isEmpty ? null : () => _restore(_fics),
                      icon: const Icon(Icons.restore, size: 18),
                      label: Text(
                        _fics.isEmpty
                            ? 'Nothing to put back'
                            : 'Put all ${_fics.length} back',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final Work work in _fics)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      key: ValueKey<String>('trash-fic-${work.id}'),
                      leading: const Icon(Icons.delete_outline),
                      title: Text(
                        work.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${work.authorLine}'
                        '${work.hiddenAt == null ? '' : ' · ${when.format(work.hiddenAt!)}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: TextButton(
                        key: ValueKey<String>('trash-restore-${work.id}'),
                        onPressed: _busy ? null : () => _restore(<Work>[work]),
                        child: const Text('Put back'),
                      ),
                    ),
                  ),
                if (_fics.isEmpty && _loaded)
                  Text(
                    'The trash is empty.',
                    key: const ValueKey<String>('trash-empty'),
                    style: theme.textTheme.bodyMedium,
                  ),
              ],
            ),
    );
  }
}
