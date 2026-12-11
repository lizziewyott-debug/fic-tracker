/// The reading settings: letters, spacing, colour, ruler and reading speed.
library;

import 'package:flutter/material.dart';

import '../../core/reader/reader_settings.dart';

/// Shows the settings sheet. Returns the new settings, or null when I close it
/// without saving.
Future<ReaderSettings?> showReaderSettingsSheet(
  BuildContext context,
  ReaderSettings current,
) {
  return showModalBottomSheet<ReaderSettings>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => _ReaderSettingsSheet(initial: current),
  );
}

class _ReaderSettingsSheet extends StatefulWidget {
  const _ReaderSettingsSheet({required this.initial});

  final ReaderSettings initial;

  @override
  State<_ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<_ReaderSettingsSheet> {
  late ReaderSettings _settings = widget.initial;

  void _set(ReaderSettings next) => setState(() => _settings = next);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text('Reading settings', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text('Letters', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final ReaderFont font in ReaderFont.values)
                  ChoiceChip(
                    label: Text(font.label),
                    selected: _settings.font == font,
                    onSelected: (bool _) =>
                        _set(_settings.copyWith(font: font)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Easy-read uses OpenDyslexic, a font made for readers with '
              'dyslexia. It is built into the app.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _SliderRow(
              label: 'Letter size',
              value: _settings.fontSize,
              min: 14,
              max: 34,
              divisions: 40,
              reading: '${_settings.fontSize.round()} pt',
              onChanged: (double value) =>
                  _set(_settings.copyWith(fontSize: value)),
            ),
            _SliderRow(
              label: 'Space between lines',
              value: _settings.lineHeight,
              min: 1.2,
              max: 2.4,
              divisions: 24,
              reading: _settings.lineHeight.toStringAsFixed(1),
              onChanged: (double value) =>
                  _set(_settings.copyWith(lineHeight: value)),
            ),
            _SliderRow(
              label: 'Side margins',
              value: _settings.margin,
              min: 8,
              max: 80,
              divisions: 36,
              reading: '${_settings.margin.round()} px',
              onChanged: (double value) =>
                  _set(_settings.copyWith(margin: value)),
            ),
            const Divider(height: 24),
            Text('How the story moves', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            SegmentedButton<ReaderFlow>(
              segments: const <ButtonSegment<ReaderFlow>>[
                ButtonSegment<ReaderFlow>(
                  value: ReaderFlow.scroll,
                  icon: Icon(Icons.swap_vert),
                  label: Text('One chapter'),
                ),
                ButtonSegment<ReaderFlow>(
                  value: ReaderFlow.pages,
                  icon: Icon(Icons.swipe),
                  label: Text('One page'),
                ),
              ],
              selected: <ReaderFlow>{_settings.flow},
              showSelectedIcon: false,
              onSelectionChanged: (Set<ReaderFlow> value) {
                if (value.isNotEmpty) {
                  _set(_settings.copyWith(flow: value.first));
                }
              },
            ),
            const SizedBox(height: 6),
            Text(
              'One chapter: the whole chapter moves as you scroll, and a swipe '
              'moves to the next chapter. One page: one page at a time, with a '
              'swipe or the arrow buttons.',
              style: theme.textTheme.bodySmall,
            ),
            const Divider(height: 24),
            Text('Colour', style: theme.textTheme.titleSmall),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sepia paper'),
              subtitle: const Text('Warm paper and soft brown letters.'),
              value: _settings.sepia,
              onChanged: (bool value) => _set(
                _settings.copyWith(
                  sepia: value,
                  highContrast: value ? false : _settings.highContrast,
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('High contrast'),
              subtitle: const Text('Black on white, or white on black.'),
              value: _settings.highContrast,
              onChanged: (bool value) => _set(
                _settings.copyWith(
                  highContrast: value,
                  sepia: value ? false : _settings.sepia,
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reading ruler'),
              subtitle: const Text(
                'A soft band that follows your place. Drag it up or down.',
              ),
              value: _settings.rulerOn,
              onChanged: (bool value) =>
                  _set(_settings.copyWith(rulerOn: value)),
            ),
            const Divider(height: 24),
            Text('Reading speed', style: theme.textTheme.titleSmall),
            _SliderRow(
              label: 'Words a minute',
              value: _settings.wordsPerMinute.toDouble(),
              min: 80,
              max: 400,
              divisions: 32,
              reading: '${_settings.wordsPerMinute} wpm',
              onChanged: (double value) =>
                  _set(_settings.copyWith(wordsPerMinute: value.round())),
            ),
            Text(
              'The time left on the page uses your own speed. Change it until '
              'the number feels right.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                TextButton(
                  onPressed: () => setState(
                    () => _settings = const ReaderSettings(),
                  ),
                  child: const Text('Back to the usual'),
                ),
                const Spacer(),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey<String>('reader-settings-save'),
                  onPressed: () => Navigator.of(context).pop(_settings),
                  child: const Text('Use these'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.reading,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String reading;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text(label)),
            Text(reading, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: reading,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
