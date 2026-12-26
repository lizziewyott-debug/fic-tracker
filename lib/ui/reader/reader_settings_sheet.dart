/// The reading settings: letters, spacing, colour, ruler and reading speed.
library;

import 'package:flutter/material.dart';

import '../../core/reader/reader_settings.dart';
import '../../core/i18n/strings.dart';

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

  String _nightLabel(ReaderNightMode mode) {
    switch (mode) {
      case ReaderNightMode.off:
        return tr('screen.reader.reader.settings.sheet.night_off');
      case ReaderNightMode.schedule:
        return tr('screen.reader.reader.settings.sheet.night_schedule');
      case ReaderNightMode.system:
        return tr('screen.reader.reader.settings.sheet.night_system');
    }
  }

  String _clock(int minutes) {
    final int safe = minutes.clamp(0, 1439);
    return '${(safe ~/ 60).toString().padLeft(2, '0')}:${(safe % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _pickNightTime({required bool start}) async {
    final int current =
        start ? _settings.nightStartMinutes : _settings.nightEndMinutes;
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: start
          ? tr('screen.reader.reader.settings.sheet.night_starts')
          : tr('screen.reader.reader.settings.sheet.night_ends'),
    );
    if (picked == null || !mounted) {
      return;
    }
    final int minutes = picked.hour * 60 + picked.minute;
    _set(start
        ? _settings.copyWith(nightStartMinutes: minutes)
        : _settings.copyWith(nightEndMinutes: minutes));
  }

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
            Text(tr('screen.reader.reader.screen.reading_settings'),
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(tr('screen.reader.reader.settings.sheet.letters'),
                style: theme.textTheme.titleSmall),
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
              tr('screen.reader.reader.settings.sheet.easy_read_uses_opendyslexic_font_made'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _SliderRow(
              label: tr('screen.reader.reader.settings.sheet.letter_size'),
              value: _settings.fontSize,
              min: 14,
              max: 34,
              divisions: 40,
              reading: tr('screen.reader.reader.settings.sheet.value1_pt',
                  <String, String>{'value1': '${_settings.fontSize.round()}'}),
              onChanged: (double value) =>
                  _set(_settings.copyWith(fontSize: value)),
            ),
            _SliderRow(
              label:
                  tr('screen.reader.reader.settings.sheet.space_between_lines'),
              value: _settings.lineHeight,
              min: 1.2,
              max: 2.4,
              divisions: 24,
              reading: _settings.lineHeight.toStringAsFixed(1),
              onChanged: (double value) =>
                  _set(_settings.copyWith(lineHeight: value)),
            ),
            _SliderRow(
              label: tr('screen.reader.reader.settings.sheet.side_margins'),
              value: _settings.margin,
              min: 8,
              max: 80,
              divisions: 36,
              reading: tr('screen.reader.reader.settings.sheet.value1_px',
                  <String, String>{'value1': '${_settings.margin.round()}'}),
              onChanged: (double value) =>
                  _set(_settings.copyWith(margin: value)),
            ),
            const Divider(height: 24),
            Text(tr('screen.reader.reader.settings.sheet.how_the_story_moves'),
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final ReaderFlow flow in ReaderFlow.values)
                  ChoiceChip(
                    key: ValueKey<String>('reader-flow-${flow.name}'),
                    avatar: Icon(
                      flow == ReaderFlow.scroll ? Icons.swap_vert : Icons.swipe,
                      size: 18,
                    ),
                    label: Text(flow == ReaderFlow.scroll
                        ? tr('screen.reader.reader.settings.sheet.one_chapter')
                        : tr('screen.reader.reader.settings.sheet.one_page')),
                    selected: _settings.flow == flow,
                    onSelected: (bool _) =>
                        _set(_settings.copyWith(flow: flow)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr('screen.reader.reader.settings.sheet.one_chapter_the_whole_chapter_moves'),
              style: theme.textTheme.bodySmall,
            ),
            const Divider(height: 24),
            Text(tr('screen.reader.reader.settings.sheet.colour'),
                style: theme.textTheme.titleSmall),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title:
                  Text(tr('screen.reader.reader.settings.sheet.sepia_paper')),
              subtitle: Text(tr(
                  'screen.reader.reader.settings.sheet.warm_paper_and_soft_brown_letters')),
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
              title:
                  Text(tr('screen.reader.reader.settings.sheet.high_contrast')),
              subtitle: Text(tr(
                  'screen.reader.reader.settings.sheet.black_on_white_or_white_on')),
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
              title:
                  Text(tr('screen.reader.reader.settings.sheet.reading_ruler')),
              subtitle: Text(
                tr('screen.reader.reader.settings.sheet.soft_band_that_follows_your_place'),
              ),
              value: _settings.rulerOn,
              onChanged: (bool value) =>
                  _set(_settings.copyWith(rulerOn: value)),
            ),
            const Divider(height: 24),
            Text(tr('screen.reader.reader.settings.sheet.night_mode'),
                style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              tr('screen.reader.reader.settings.sheet.night_mode_note'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final ReaderNightMode mode in ReaderNightMode.values)
                  ChoiceChip(
                    key: ValueKey<String>('reader-night-${mode.name}'),
                    label: Text(_nightLabel(mode)),
                    selected: _settings.nightMode == mode,
                    onSelected: (bool _) =>
                        _set(_settings.copyWith(nightMode: mode)),
                  ),
              ],
            ),
            if (_settings.nightMode == ReaderNightMode.schedule) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('reader-night-start'),
                      onPressed: () => _pickNightTime(start: true),
                      child: Text(tr(
                        'screen.reader.reader.settings.sheet.night_starts_value1',
                        <String, String>{
                          'value1': _clock(_settings.nightStartMinutes),
                        },
                      )),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey<String>('reader-night-end'),
                      onPressed: () => _pickNightTime(start: false),
                      child: Text(tr(
                        'screen.reader.reader.settings.sheet.night_ends_value1',
                        <String, String>{
                          'value1': _clock(_settings.nightEndMinutes),
                        },
                      )),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr('screen.reader.reader.settings.sheet.night_times_can_go_over_midnight'),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const Divider(height: 24),
            Text(tr('screen.reader.reader.settings.sheet.reading_speed'),
                style: theme.textTheme.titleSmall),
            _SliderRow(
              label: tr('screen.reader.reader.settings.sheet.words_minute'),
              value: _settings.wordsPerMinute.toDouble(),
              min: 80,
              max: 400,
              divisions: 32,
              reading: tr('screen.reader.reader.settings.sheet.value1_wpm',
                  <String, String>{'value1': '${_settings.wordsPerMinute}'}),
              onChanged: (double value) =>
                  _set(_settings.copyWith(wordsPerMinute: value.round())),
            ),
            Text(
              tr('screen.reader.reader.settings.sheet.the_time_left_on_the_page'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TextButton(
                  onPressed: () => setState(
                    () => _settings = const ReaderSettings(),
                  ),
                  child: Text(tr(
                      'screen.reader.reader.settings.sheet.back_to_the_usual')),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(tr('common.cancel')),
                ),
                FilledButton(
                  key: const ValueKey<String>('reader-settings-save'),
                  onPressed: () => Navigator.of(context).pop(_settings),
                  child:
                      Text(tr('screen.reader.reader.settings.sheet.use_these')),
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
