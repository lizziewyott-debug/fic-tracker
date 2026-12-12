/// Share a theme as a file: write one of my themes, or open one from a friend.
///
/// A theme file holds only colours and a name. The screen shows what the theme
/// looks like before it is added, and warns when the text would be hard to
/// read. Nothing in a file is run, and nothing is overwritten without asking.
library;

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../theme/palettes.dart';
import '../../theme/theme_controller.dart';
import '../../theme/theme_share.dart';
import '../downloads/folder_picker.dart';

class ThemeShareScreen extends StatelessWidget {
  const ThemeShareScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (BuildContext context) => const ThemeShareScreen(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ThemeController themes = AppScope.of(context).themes;
    return Scaffold(
      appBar: AppBar(title: const Text('Theme files')),
      body: AnimatedBuilder(
        animation: themes,
        builder: (BuildContext context, Widget? child) {
          final int mine = themes.customPalettes.length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: <Widget>[
              Text(
                'A theme file holds colours and a name. It holds nothing else, '
                'and Fic Tracker never runs anything from a file. You can send '
                'the file to a friend, or open one they send you.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 20),
              Text('Send one of my themes', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                mine == 0
                    ? 'You have no themes of your own yet. Make one in Themes '
                        'first, then come back here.'
                    : 'Choose one of your $mine theme(s), then choose the folder '
                        'for the file.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('theme-share-export'),
                onPressed: mine == 0 ? null : () => _export(context, themes),
                icon: const Icon(Icons.upload_file),
                label: const Text('Export one of my themes'),
              ),
              const SizedBox(height: 24),
              Text('Open a theme file', style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                'The file ends in .$kThemeFileExtension. You see the theme '
                'before it is added, and a warning if the text is hard to read.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const ValueKey<String>('theme-share-import'),
                onPressed: () => _import(context),
                icon: const Icon(Icons.folder_open),
                label: const Text('Open a theme file'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _export(BuildContext context, ThemeController themes) async {
    final AppPalette? chosen = await showDialog<AppPalette>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Which theme?'),
        children: <Widget>[
          for (final AppPalette palette in themes.customPalettes)
            SimpleDialogOption(
              key: ValueKey<String>('theme-share-pick-${palette.id}'),
              onPressed: () => Navigator.of(context).pop(palette),
              child: Text(palette.name),
            ),
        ],
      ),
    );
    if (chosen == null || !context.mounted) {
      return;
    }
    final String? folder = await pickWritableFolder(
      context,
      title: 'Where should the theme file go?',
      refusal: 'Fic Tracker cannot write in that folder. Try another folder.',
    );
    if (folder == null || !context.mounted) {
      return;
    }
    try {
      final String path = await writeThemeFile(chosen, folder);
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Theme file written: ${p.basename(path)}.'),
      ));
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('The theme file could not be written: $error'),
      ));
    }
  }

  Future<void> _import(BuildContext context) async {
    String? text;
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        dialogTitle: 'Choose a theme file',
        type: FileType.custom,
        allowedExtensions: <String>[kThemeFileExtension, 'json'],
      );
      if (picked == null) {
        return;
      }
      final int? size = await picked.length();
      if (size != null && size <= kThemeFileMaxBytes) {
        text = utf8.decode(await picked.readAsBytes(), allowMalformed: true);
      }
    } on Object {
      text = null;
    }
    if (!context.mounted) {
      return;
    }
    if (text == null) {
      await _sayCannotOpen(context);
      return;
    }
    await addThemeFromText(context, text);
  }

  Future<void> _sayCannotOpen(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('This file cannot be used'),
        content: const Text(
          'The file could not be read. Choose a theme file that ends in '
          '.$kThemeFileExtension.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

/// Reads theme text, then shows the preview. Returns the theme I added, or
/// null when the file was refused or I cancelled.
///
/// This is public so the screen and a test use exactly the same path.
Future<AppPalette?> addThemeFromText(BuildContext context, String text) async {
  final ThemeFileResult result = parseThemeText(text);
  final AppPalette? palette = result.palette;
  if (palette == null) {
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const ValueKey<String>('theme-share-problem'),
        title: const Text('This file cannot be used'),
        content: Text(result.error ?? 'This file is not a Fic Tracker theme.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    return null;
  }
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => _ThemePreviewDialog(palette: palette),
  );
  if (go != true || !context.mounted) {
    return null;
  }
  final ThemeController themes = AppScope.of(context).themes;
  final AppPalette saved = _withFreeName(palette, themes);
  await themes.saveCustom(saved);
  if (!context.mounted) {
    return saved;
  }
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text('The theme "${saved.name}" was added. Choose it in Themes.'),
  ));
  return saved;
}

/// A theme with a name and an id that no other theme of mine uses.
AppPalette _withFreeName(AppPalette palette, ThemeController themes) {
  final Set<String> names = <String>{
    for (final AppPalette mine in themes.customPalettes)
      mine.name.trim().toLowerCase(),
  };
  String name = palette.name;
  for (int n = 2; names.contains(name.toLowerCase()); n++) {
    name = '${palette.name} ($n)';
  }
  return palette.copyWith(
    id: 'custom_${DateTime.now().millisecondsSinceEpoch}_file',
    name: name,
    isCustom: true,
  );
}

/// Shows the colours of [palette], a sample of text, and the warning.
class _ThemePreviewDialog extends StatelessWidget {
  const _ThemePreviewDialog({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text('Add "${palette.name}"?'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                key: const ValueKey<String>('theme-share-preview'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      palette.name,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'A fic title in this theme',
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Body text looks like this, with the smaller line '
                            'below it.',
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'By an author, 12,000 words',
                            style: TextStyle(
                              color: palette.mutedText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                key: const ValueKey<String>('theme-share-swatches'),
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final String key in kThemeColourKeys)
                    _Swatch(
                      colour: _colourFor(palette, key),
                      label: key,
                    ),
                ],
              ),
              if (!palette.isReadable) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey<String>('theme-share-warning'),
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
                        color: theme.colorScheme.onErrorContainer,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Readability warning: the text is hard to read on '
                          'this background '
                          '(${palette.bodyContrast.toStringAsFixed(1)}:1; '
                          '4.5:1 is the usual minimum). You can still add it.',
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
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('theme-share-add'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Add this theme'),
        ),
      ],
    );
  }

  static Color _colourFor(AppPalette palette, String key) {
    switch (key) {
      case 'background':
        return palette.background;
      case 'surface':
        return palette.surface;
      case 'surfaceAlt':
        return palette.surfaceAlt;
      case 'primary':
        return palette.primary;
      case 'onPrimary':
        return palette.onPrimary;
      case 'text':
        return palette.text;
      case 'mutedText':
        return palette.mutedText;
      case 'border':
        return palette.border;
      default:
        return palette.accent;
    }
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.colour, required this.label});

  final Color colour;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: colour,
          borderRadius: BorderRadius.circular(6),
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
    );
  }
}
