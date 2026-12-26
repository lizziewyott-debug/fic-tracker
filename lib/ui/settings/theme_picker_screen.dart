/// Theme picker: live previews for every theme, plus my own themes.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';
import '../../theme/theme_controller.dart';
import '../../core/i18n/strings.dart';

class ThemePickerScreen extends StatelessWidget {
  const ThemePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final AppScope scope = AppScope.of(context);
    final ThemeController themes = scope.themes;

    return Scaffold(
      appBar:
          AppBar(title: Text(tr('screen.settings.theme.picker.screen.themes'))),
      body: AnimatedBuilder(
        animation: themes,
        builder: (BuildContext context, Widget? child) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: <Widget>[
              Text(
                tr('screen.settings.theme.picker.screen.tap_theme_to_use_it_each'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              _PaletteGroup(
                title: tr('screen.settings.theme.picker.screen.light_themes'),
                palettes: themes.availableFor(dark: false),
                selectedId: themes.lightPalette.id,
                onSelect: themes.selectPalette,
              ),
              const SizedBox(height: 20),
              _PaletteGroup(
                title: tr('screen.settings.theme.picker.screen.dark_themes'),
                palettes: themes.availableFor(dark: true),
                selectedId: themes.darkPalette.id,
                onSelect: themes.selectPalette,
              ),
              const SizedBox(height: 20),
              _CustomThemes(
                scope: scope,
                themes: themes,
              ),
              const SizedBox(height: 20),
              Text(
                tr('screen.settings.theme.picker.screen.to_make_the_app_follow_your'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PaletteGroup extends StatelessWidget {
  const _PaletteGroup({
    required this.title,
    required this.palettes,
    required this.selectedId,
    required this.onSelect,
  });

  final String title;
  final List<AppPalette> palettes;
  final String selectedId;
  final Future<void> Function(AppPalette palette) onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: palettes
              .map(
                (AppPalette palette) => _PalettePreview(
                  palette: palette,
                  selected: palette.id == selectedId,
                  onTap: () => onSelect(palette),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _PalettePreview extends StatelessWidget {
  const _PalettePreview({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: ValueKey<String>('theme-${palette.id}'),
      button: true,
      selected: selected,
      label: tr('screen.settings.theme.picker.screen.value1_theme',
          <String, String>{'value1': palette.name}),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 152,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? palette.primary : palette.border,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      tr('screen.settings.theme.picker.screen.aa'),
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 64,
                      height: 5,
                      decoration: BoxDecoration(
                        color: palette.primary,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: 92,
                      height: 4,
                      decoration: BoxDecoration(
                        color: palette.mutedText.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      palette.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_circle, size: 16, color: palette.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomThemes extends StatelessWidget {
  const _CustomThemes({required this.scope, required this.themes});

  final AppScope scope;
  final ThemeController themes;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<AppPalette> custom = themes.customPalettes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(tr('screen.settings.theme.picker.screen.your_themes'),
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          tr('screen.settings.theme.picker.screen.make_theme_of_your_own_fic'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (custom.isEmpty)
          Text(
              tr('screen.settings.theme.picker.screen.no_themes_of_your_own_yet'),
              style: theme.textTheme.bodyMedium)
        else
          ...custom.map(
            (AppPalette palette) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _PaletteDots(palette: palette),
              title: Text(palette.name),
              subtitle: Text(
                palette.isReadable
                    ? tr(
                        'screen.settings.theme.picker.screen.text_is_easy_to_read')
                    : tr(
                        'screen.settings.theme.picker.screen.text_may_be_hard_to_read',
                        <String, String>{
                            'value1': palette.bodyContrast.toStringAsFixed(1)
                          }),
                style: TextStyle(
                  color: palette.isReadable ? null : theme.colorScheme.error,
                ),
              ),
              trailing: Wrap(
                spacing: 4,
                children: <Widget>[
                  TextButton(
                    onPressed: () => _rename(context, palette),
                    child:
                        Text(tr('screen.tags.bookmark.tag.edit.screen.rename')),
                  ),
                  TextButton(
                    onPressed: () => _delete(context, palette),
                    child:
                        Text(tr('screen.settings.theme.picker.screen.delete')),
                  ),
                ],
              ),
              onTap: () => themes.selectPalette(palette),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const ValueKey<String>('new-custom-theme'),
          onPressed: () => _create(context),
          icon: const Icon(Icons.add),
          label:
              Text(tr('screen.settings.theme.picker.screen.new_custom_theme')),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context) async {
    final Brightness brightness = Theme.of(context).brightness;
    final String? name = await _askName(context,
        title: tr('screen.settings.theme.picker.screen.name_your_theme'));
    if (name == null || name.trim().isEmpty || !context.mounted) {
      return;
    }
    final AppPalette base = themes.paletteFor(brightness);
    final AppPalette draft = themes.draftCustomTheme(base, name.trim());
    final AppPalette? made = await showDialog<AppPalette>(
      context: context,
      builder: (BuildContext dialogContext) => _CustomThemeDialog(
        initial: draft,
        themes: themes,
      ),
    );
    if (made == null) {
      return;
    }
    await themes.saveCustom(made);
    await themes.selectPalette(made);
  }

  Future<void> _rename(BuildContext context, AppPalette palette) async {
    final String? name = await _askName(
      context,
      title: tr('screen.settings.theme.picker.screen.rename_theme'),
      initial: palette.name,
    );
    if (name == null || name.trim().isEmpty) {
      return;
    }
    await themes.renameCustom(palette.id, name.trim());
  }

  Future<void> _delete(BuildContext context, AppPalette palette) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title:
            Text(tr('screen.settings.theme.picker.screen.delete_this_theme')),
        content: Text(
          tr('screen.settings.theme.picker.screen.value1_will_be_removed_the_app',
              <String, String>{'value1': palette.name}),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('screen.settings.theme.picker.screen.delete_theme')),
          ),
        ],
      ),
    );
    if (go == true) {
      await themes.deleteCustom(palette.id);
    }
  }

  Future<String?> _askName(
    BuildContext context, {
    required String title,
    String initial = '',
  }) {
    final TextEditingController controller =
        TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('screen.settings.theme.picker.screen.theme_name'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (String value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(tr('screen.settings.privacy.screen.continue')),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }
}

class _PaletteDots extends StatelessWidget {
  const _PaletteDots({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: palette.border),
          ),
        ),
        const SizedBox(width: 4),
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: palette.primary,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }
}

/// Editor for one custom theme. Returns the saved palette, or null.
class _CustomThemeDialog extends StatefulWidget {
  const _CustomThemeDialog({required this.initial, required this.themes});

  final AppPalette initial;
  final ThemeController themes;

  @override
  State<_CustomThemeDialog> createState() => _CustomThemeDialogState();
}

class _CustomThemeDialogState extends State<_CustomThemeDialog> {
  late AppPalette _palette = widget.initial;
  late final TextEditingController _nameController =
      TextEditingController(text: widget.initial.name);

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  static const List<Color> _backgroundChoices = <Color>[
    Color(0xFFFFFFFF),
    Color(0xFFFBF6EE),
    Color(0xFFF6E7D8),
    Color(0xFFEAF3E6),
    Color(0xFFE4EEF8),
    Color(0xFFF1E8F7),
    Color(0xFFFFF1DC),
    Color(0xFFFBE6E6),
    Color(0xFF5B2A5E),
    Color(0xFF2B2B2B),
    Color(0xFF1B1B1B),
    Color(0xFF23301F),
    Color(0xFF1F2738),
    Color(0xFF3A2030),
    Color(0xFF4A2E23),
    Color(0xFF0F2B2B),
  ];

  static const List<Color> _surfaceChoices = <Color>[
    Color(0xFFFFFFFF),
    Color(0xFFFFF6EC),
    Color(0xFFF6E7D8),
    Color(0xFFEFEFEF),
    Color(0xFFE6E6E6),
    Color(0xFF3A3A3A),
    Color(0xFF2B2B2B),
    Color(0xFF222222),
  ];

  static const List<Color> _textChoices = <Color>[
    Color(0xFF1B1B1B),
    Color(0xFF2E2E2E),
    Color(0xFF3F3F46),
    Color(0xFF5B2A5E),
    Color(0xFF990000),
    Color(0xFFF5F5F5),
    Color(0xFFFFFFFF),
    Color(0xFFFFF6EC),
    Color(0xFFD8C7DC),
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text(tr('screen.settings.theme.picker.screen.edit_value1',
          <String, String>{'value1': _palette.name})),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                decoration: InputDecoration(
                  labelText:
                      tr('screen.settings.theme.picker.screen.theme_name'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                controller: _nameController,
                onChanged: (String value) =>
                    setState(() => _palette = _palette.copyWith(name: value)),
              ),
              const SizedBox(height: 14),
              _preview(),
              const SizedBox(height: 14),
              _swatchPicker(
                label: tr('screen.settings.theme.picker.screen.background'),
                choices: _backgroundChoices,
                current: _palette.background,
                onPick: (Color c) => setState(
                  () => _palette = _palette.copyWith(
                    background: c,
                    family: c.computeLuminance() < 0.4
                        ? PaletteFamily.dark
                        : PaletteFamily.light,
                  ),
                ),
              ),
              _swatchPicker(
                label: tr('screen.settings.theme.picker.screen.cards'),
                choices: _surfaceChoices,
                current: _palette.surface,
                onPick: (Color c) => setState(
                  () => _palette = _palette.copyWith(surface: c, surfaceAlt: c),
                ),
              ),
              _swatchPicker(
                label: tr('screen.settings.theme.picker.screen.text'),
                choices: _textChoices,
                current: _palette.text,
                onPick: (Color c) => setState(
                  () => _palette = _palette.copyWith(
                    text: c,
                    mutedText: Color.lerp(c, _palette.background, 0.25) ?? c,
                  ),
                ),
              ),
              _swatchPicker(
                label: tr('screen.settings.theme.picker.screen.accent'),
                choices: _textChoices,
                current: _palette.primary,
                onPick: (Color c) => setState(
                  () => _palette = _palette.copyWith(primary: c, accent: c),
                ),
              ),
              if (!_palette.isReadable) ...<Widget>[
                const SizedBox(height: 10),
                Container(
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
                          tr(
                              'screen.settings.theme.picker.screen.readability_warning_the_text_is_hard',
                              <String, String>{
                                'value1':
                                    _palette.bodyContrast.toStringAsFixed(1)
                              }),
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
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          key: const ValueKey<String>('save-custom-theme'),
          onPressed: _palette.name.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_palette),
          child: Text(tr('screen.settings.theme.picker.screen.save_theme')),
        ),
      ],
    );
  }

  Widget _preview() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _palette.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            _palette.name.trim().isEmpty
                ? tr('screen.settings.theme.picker.screen.your_theme')
                : _palette.name,
            style: TextStyle(
              color: _palette.text,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _palette.surface,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  tr('screen.settings.theme.picker.screen.sample_story_title'),
                  style: TextStyle(color: _palette.text, fontSize: 12),
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _palette.primary,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    tr('help.reading.topic'),
                    style: TextStyle(
                      color: _palette.onPrimary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _swatchPicker({
    required String label,
    required List<Color> choices,
    required Color current,
    required ValueChanged<Color> onPick,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: choices.map((Color choice) {
              final bool chosen = choice.toARGB32() == current.toARGB32();
              return InkWell(
                onTap: () => onPick(choice),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: choice,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: chosen
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: chosen ? 2.5 : 1,
                    ),
                  ),
                  child: chosen
                      ? Icon(
                          Icons.check,
                          size: 15,
                          color: choice.computeLuminance() < 0.5
                              ? Colors.white
                              : Colors.black,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
