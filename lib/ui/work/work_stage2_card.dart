/// The Stage 2 extras on one fic: Up next, the podfic file, what changed and
/// the notes export.
///
/// Everything here is about this fic and this device. A podfic file is chosen
/// from the device and is never downloaded by the app.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/downloads/chapter_change_store.dart';
import '../../core/models/work.dart';
import '../../core/podfic/podfic_store.dart';
import '../../core/reading/up_next_store.dart';
import '../export/notes_export_screen.dart';
import 'chapter_changes_screen.dart';
import 'podfic_player_screen.dart';

class WorkStage2Card extends StatefulWidget {
  const WorkStage2Card({super.key, required this.work, this.onChanged});

  final Work work;
  final VoidCallback? onChanged;

  @override
  State<WorkStage2Card> createState() => _WorkStage2CardState();
}

class _WorkStage2CardState extends State<WorkStage2Card> {
  bool _loading = true;
  bool _inUpNext = false;
  PodficTrack? _podfic;
  int _changes = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final int? id = widget.work.id;
    if (id == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }
    final AppScope scope = AppScope.of(context);
    final bool inQueue =
        await UpNextStore.fromAppDatabase(scope.database).contains(id);
    final PodficTrack? podfic =
        await PodficStore.fromAppDatabase(scope.database).of(id);
    final int changes =
        await ChapterChangeStore.fromAppDatabase(scope.database).countFor(id);
    if (!mounted) {
      return;
    }
    setState(() {
      _inUpNext = inQueue;
      _podfic = podfic;
      _changes = changes;
      _loading = false;
    });
  }

  Future<void> _toggleUpNext() async {
    final int? id = widget.work.id;
    if (id == null || _busy) {
      return;
    }
    setState(() => _busy = true);
    final AppScope scope = AppScope.of(context);
    final UpNextStore queue = UpNextStore.fromAppDatabase(scope.database);
    final bool now;
    if (_inUpNext) {
      await queue.remove(id);
      now = false;
    } else {
      now = await queue.add(id);
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _inUpNext = now;
      _busy = false;
    });
    widget.onChanged?.call();
    _say(now
        ? 'Added to Up next. It is at the end of the queue.'
        : 'Removed from Up next.');
  }

  Future<void> _moveUp() async {
    final int? id = widget.work.id;
    if (id == null) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    final UpNextStore queue = UpNextStore.fromAppDatabase(scope.database);
    final List<UpNextEntry> entries = await queue.entries();
    final int at = entries.indexWhere((UpNextEntry e) => e.workId == id);
    if (at <= 0) {
      return;
    }
    await queue.move(id, at - 1);
    if (mounted) {
      widget.onChanged?.call();
      _say('Moved up one place.');
    }
  }

  Future<void> _choosePodfic() async {
    final int? id = widget.work.id;
    if (id == null || _busy) {
      return;
    }
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: 'Choose the podfic audio file you already have',
        type: FileType.custom,
        allowedExtensions: <String>[
          'mp3',
          'm4a',
          'm4b',
          'aac',
          'ogg',
          'opus',
          'wav',
          'flac',
        ],
      );
      final String? path = picked?.path;
      if (path == null || !mounted) {
        return;
      }
      if (!File(path).existsSync()) {
        _say('That file cannot be read. It was not added.');
        return;
      }
      setState(() => _busy = true);
      final AppScope scope = AppScope.of(context);
      await PodficStore.fromAppDatabase(scope.database)
          .attach(id, path, title: picked!.name);
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      await _load();
      widget.onChanged?.call();
      if (mounted) {
        _say('The podfic is attached. Your place starts at the beginning.');
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say('The audio file could not be chosen: $error');
      }
    }
  }

  Future<void> _removePodfic() async {
    final int? id = widget.work.id;
    if (id == null) {
      return;
    }
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Remove the podfic from this fic?'),
        content: const Text(
          'Fic Tracker forgets the file and where you stopped listening. The '
          'audio file itself is not deleted.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    await PodficStore.fromAppDatabase(scope.database).detach(id);
    if (!mounted) {
      return;
    }
    await _load();
    widget.onChanged?.call();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Work work = widget.work;
    final int? id = work.id;
    if (_loading || id == null) {
      return const SizedBox.shrink();
    }
    final PodficTrack? podfic = _podfic;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.queue_music_outlined,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Up next and audio', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (_inUpNext)
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('work-up-next'),
                    onPressed: _busy ? null : _toggleUpNext,
                    icon: const Icon(Icons.playlist_add_check),
                    label: const Text('In Up next · remove'),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey<String>('work-up-next'),
                    onPressed: _busy ? null : _toggleUpNext,
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('Add to Up next'),
                  ),
                if (_inUpNext)
                  TextButton.icon(
                    onPressed: _busy ? null : _moveUp,
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    label: const Text('Move up'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Up next is a short queue of what you mean to read soon. It '
              'stays on this device.',
              style: theme.textTheme.bodySmall,
            ),
            const Divider(height: 24),
            if (podfic == null) ...<Widget>[
              Text('Podfic', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Play an audio file you already have. Fic Tracker never '
                'downloads a podfic.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('work-podfic-choose'),
                onPressed: _busy ? null : _choosePodfic,
                icon: const Icon(Icons.audio_file_outlined),
                label: const Text('Choose an audio file'),
              ),
            ] else ...<Widget>[
              Text('Podfic', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(podfic.title?.trim().isNotEmpty == true
                  ? podfic.title!
                  : podfic.fileName),
              Text(
                podfic.positionMs > 0
                    ? 'You stopped at ${_clock(Duration(milliseconds: podfic.positionMs))}.'
                    : 'You have not started this podfic yet.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('work-podfic-play'),
                    onPressed: () async {
                      await PodficPlayerScreen.open(
                        context,
                        workId: id,
                        workTitle: work.title,
                      );
                      await _load();
                    },
                    icon: const Icon(Icons.headphones),
                    label: const Text('Play the podfic'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _choosePodfic,
                    child: const Text('Change the file'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _removePodfic,
                    child: const Text('Remove'),
                  ),
                ],
              ),
            ],
            if (_changes > 0) ...<Widget>[
              const Divider(height: 24),
              Text('What changed', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'AO3 changed $_changes '
                '${_changes == 1 ? 'chapter' : 'chapters'} since your last '
                'download.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('work-what-changed'),
                onPressed: () => ChapterChangesScreen.open(
                  context,
                  workId: id,
                  workTitle: work.title,
                ),
                icon: const Icon(Icons.difference_outlined),
                label: const Text('See what changed'),
              ),
            ],
            const Divider(height: 24),
            Text('My words', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('work-export-notes'),
                onPressed: () => NotesExportScreen.open(
                  context,
                  workId: id,
                  workTitle: work.title,
                ),
                icon: const Icon(Icons.ios_share),
                label: const Text('Export this fic\'s highlights'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _clock(Duration value) {
    final int hours = value.inHours;
    final int minutes = value.inMinutes.remainder(60);
    final int seconds = value.inSeconds.remainder(60);
    String two(int part) => part.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '$minutes:${two(seconds)}';
  }
}
