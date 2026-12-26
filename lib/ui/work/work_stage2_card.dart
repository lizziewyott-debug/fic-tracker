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
import '../../core/i18n/strings.dart';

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
        ? tr('screen.work.work.stage2.card.added_to_up_next_it_is')
        : tr('screen.work.work.stage2.card.removed_from_up_next'));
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
      _say(tr('screen.work.work.stage2.card.moved_up_one_place'));
    }
  }

  Future<void> _choosePodfic() async {
    final int? id = widget.work.id;
    if (id == null || _busy) {
      return;
    }
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle:
            tr('screen.work.work.stage2.card.choose_the_podfic_audio_file_you'),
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
        _say(tr('screen.work.work.stage2.card.that_file_cannot_be_read_it'));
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
        _say(tr(
            'screen.work.work.stage2.card.the_podfic_is_attached_your_place'));
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _say(tr('screen.work.work.stage2.card.the_audio_file_could_not_be',
            <String, String>{'value1': describeProblem(error).message}));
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
        title: Text(
            tr('screen.work.work.stage2.card.remove_the_podfic_from_this_fic')),
        content: Text(
          tr('screen.work.work.stage2.card.fic_tracker_forgets_the_file_and'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.reader.quotes.screen.remove')),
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
                Text(tr('screen.work.work.stage2.card.up_next_and_audio'),
                    style: theme.textTheme.titleMedium),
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
                    label: Text(
                        tr('screen.work.work.stage2.card.in_up_next_remove')),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey<String>('work-up-next'),
                    onPressed: _busy ? null : _toggleUpNext,
                    icon: const Icon(Icons.playlist_add),
                    label:
                        Text(tr('screen.work.work.stage2.card.add_to_up_next')),
                  ),
                if (_inUpNext)
                  TextButton.icon(
                    onPressed: _busy ? null : _moveUp,
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    label: Text(tr('screen.tbr.tbr.screen.move_up')),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr('screen.work.work.stage2.card.up_next_is_short_queue_of'),
              style: theme.textTheme.bodySmall,
            ),
            const Divider(height: 24),
            if (podfic == null) ...<Widget>[
              Text(tr('screen.work.podfic.player.screen.podfic'),
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                tr('screen.work.work.stage2.card.play_an_audio_file_you_already'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('work-podfic-choose'),
                onPressed: _busy ? null : _choosePodfic,
                icon: const Icon(Icons.audio_file_outlined),
                label: Text(
                    tr('screen.work.work.stage2.card.choose_an_audio_file')),
              ),
            ] else ...<Widget>[
              Text(tr('screen.work.podfic.player.screen.podfic'),
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(podfic.title?.trim().isNotEmpty == true
                  ? podfic.title!
                  : podfic.fileName),
              Text(
                podfic.positionMs > 0
                    ? tr(
                        'screen.work.work.stage2.card.you_stopped_at_value1',
                        <String, String>{
                            'value1': _clock(
                                Duration(milliseconds: podfic.positionMs))
                          })
                    : tr(
                        'screen.work.work.stage2.card.you_have_not_started_this_podfic'),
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
                    label: Text(
                        tr('screen.work.work.stage2.card.play_the_podfic')),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _choosePodfic,
                    child: Text(
                        tr('screen.work.work.stage2.card.change_the_file')),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _removePodfic,
                    child: Text(tr('screen.reader.quotes.screen.remove')),
                  ),
                ],
              ),
            ],
            if (_changes > 0) ...<Widget>[
              const Divider(height: 24),
              Text(tr('screen.work.chapter.changes.screen.what_changed'),
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                tr(
                    'screen.work.work.stage2.card.ao3_changed_value1_value2_since_your',
                    <String, String>{
                      'value1': '$_changes',
                      'value2': _changes == 1 ? 'chapter' : 'chapters'
                    }),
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
                label:
                    Text(tr('screen.work.work.stage2.card.see_what_changed')),
              ),
            ],
            const Divider(height: 24),
            Text(tr('screen.work.work.stage2.card.my_words'),
                style: theme.textTheme.titleSmall),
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
                label: Text(tr(
                    'screen.work.work.stage2.card.export_this_fic_highlights')),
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
