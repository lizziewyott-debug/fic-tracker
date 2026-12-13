/// One short line of my content notes, under a title on a reading list.
///
/// It shows nothing when the switch is off or the fic has no notes. It reads
/// only the settings on this device: no network, no AO3.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/models/work.dart';
import '../../core/reading/content_notes.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

class ContentNoteLine extends StatefulWidget {
  const ContentNoteLine({super.key, required this.work});

  final Work work;

  @override
  State<ContentNoteLine> createState() => _ContentNoteLineState();
}

class _ContentNoteLineState extends State<ContentNoteLine> {
  String _line = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final int? id = widget.work.id;
    if (id == null) {
      return;
    }
    final ContentNotes store = ContentNotes(AppScope.of(context).settingsDao);
    final bool show = await store.showOnLists();
    if (!show) {
      if (mounted && _line.isNotEmpty) {
        setState(() => _line = '');
      }
      return;
    }
    final String line = ContentNotes.line(await store.forWork(id));
    if (mounted && line != _line) {
      setState(() => _line = line);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_line.isEmpty) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Semantics(
      label: tr('screen.reading.content.note.line.my_content_notes_value1',
          <String, String>{'value1': _line}),
      child: Text(
        _line,
        key: const ValueKey<String>('content-note-line'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
      ),
    );
  }
}
