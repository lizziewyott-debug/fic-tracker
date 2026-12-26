/// What's new: the notes shown after an update, and a screen to reopen them.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../core/updates/whats_new.dart';
import '../../theme/palettes.dart';

/// Checks once when the app opens whether the version changed since the last
/// time the notes were shown. A fresh install records the version quietly.
class WhatsNewPrompt extends StatefulWidget {
  const WhatsNewPrompt({super.key, required this.child});

  final Widget child;

  @override
  State<WhatsNewPrompt> createState() => _WhatsNewPromptState();
}

class _WhatsNewPromptState extends State<WhatsNewPrompt> {
  bool _checked = false;
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_checked) {
      return;
    }
    _checked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  Future<void> _maybeShow() async {
    if (!mounted || _open) {
      return;
    }
    final AppScope scope = AppScope.of(context);
    if (scope.updates == null) {
      return;
    }
    // Only open by itself for a version this build has notes for.
    if (releaseNoteFor(scope.appVersion) == null) {
      return;
    }
    final WhatsNewStore store = WhatsNewStore(scope.settingsDao);
    bool hasLibrary = false;
    try {
      hasLibrary = await scope.workDao.totalCount() > 0;
    } on Object {
      hasLibrary = false;
    }
    final bool show = await store.shouldShowAfterUpdate(scope.appVersion,
        hasLibrary: hasLibrary);
    if (!show || !mounted) {
      return;
    }
    _open = true;
    final List<ReleaseNote> notes = releaseNotesFor(scope.appVersion);
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        key: const ValueKey<String>('whats-new-after-update'),
        title: Text(tr('whats_new.after_update_title',
            <String, String>{'value1': scope.appVersion})),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final ReleaseNote note in notes)
                  ReleaseNoteView(note: note),
                const SizedBox(height: 8),
                Text(
                  tr('whats_new.reopen_hint'),
                  style: Theme.of(dialogContext).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          FilledButton(
            key: const ValueKey<String>('whats-new-close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.close')),
          ),
        ],
      ),
    );
    await store.markSeen(scope.appVersion);
    if (mounted) {
      setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One release note: version, date, title and its lines.
class ReleaseNoteView extends StatelessWidget {
  const ReleaseNoteView({super.key, required this.note});

  final ReleaseNote note;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      key: ValueKey<String>('whats-new-${note.version}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          tr('whats_new.version_date', <String, String>{
            'value1': note.version,
            'value2': note.date,
          }),
          style: theme.textTheme.labelLarge
              ?.copyWith(color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 4),
        Text(
          note.title,
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        for (final String item in note.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('•  '),
                Expanded(child: Text(item, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}

/// The screen that lists the release notes and can be opened at any time.
class WhatsNewScreen extends StatelessWidget {
  const WhatsNewScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const WhatsNewScreen(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppScope scope = AppScope.of(context);
    final AppPalette palette = scope.themes.paletteFor(theme.brightness);
    final List<ReleaseNote> notes = releaseNotesFor(scope.appVersion);
    return Scaffold(
      appBar: AppBar(title: Text(tr('whats_new.title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('whats_new.current_version',
                <String, String>{'value1': scope.appVersion}),
            key: const ValueKey<String>('whats-new-current'),
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 12),
          if (notes.isEmpty)
            Text(tr('whats_new.no_notes'),
                key: const ValueKey<String>('whats-new-empty'))
          else
            for (final ReleaseNote note in notes) ...<Widget>[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: ReleaseNoteView(note: note),
                ),
              ),
              const SizedBox(height: 10),
            ],
          Text(
            tr('whats_new.reopen_hint'),
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ],
      ),
    );
  }
}
