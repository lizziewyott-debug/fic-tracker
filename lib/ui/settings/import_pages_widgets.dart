/// Shared controls for page-limited bookmark imports: the "Pages per import"
/// setting, the estimate before a run, progress, and the four controls.
library;

import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/sync/import_page_math.dart';
import '../../core/sync/page_import_position.dart';
import '../../core/sync/sync_models.dart';

const List<int> kPagesPerImportChoices = <int>[1, 2, 3, 5, 10, 20];
const int _kCustomChoice = -1;

/// The "Pages per import" picker with the plain time estimate under it.
class PagesPerImportControl extends StatelessWidget {
  const PagesPerImportControl({
    super.key,
    required this.settings,
    required this.onChanged,
    this.keyPrefix = 'import',
    this.position,
    this.totalPages,
    this.lastPage,
  });

  final SyncSettings settings;
  final ValueChanged<SyncSettings> onChanged;
  final String keyPrefix;
  final ImportPosition? position;
  final int? totalPages;
  final int? lastPage;

  Future<void> _custom(BuildContext context) async {
    final TextEditingController typed = TextEditingController(
      text: settings.pagesPerImport > 0 ? '${settings.pagesPerImport}' : '',
    );
    String? error;
    final int? value = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(tr('import.pages.custom_title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(tr('import.pages.custom_help')),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('import-pages-custom-field'),
                controller: typed,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('import.pages.setting_title'),
                  errorText: error,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('import-pages-custom-save'),
              onPressed: () {
                final int? number = int.tryParse(typed.text.trim());
                if (number == null || number < 1 || number > 500) {
                  setDialogState(() => error = tr('import.pages.custom_error'));
                  return;
                }
                Navigator.of(dialogContext).pop(number);
              },
              child: Text(tr('common.save')),
            ),
          ],
        ),
      ),
    );
    if (value != null) {
      onChanged(settings.copyWith(pagesPerImport: value));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int current = settings.pagesPerImport;
    final bool custom =
        current > 0 && !kPagesPerImportChoices.contains(current);
    final int dropdownValue = custom ? current : current;
    final int? total = totalPages ?? position?.totalPages;
    final int? last = lastPage ?? position?.lastPage;
    final String estimate = importEstimateText(
      current,
      totalPages: total,
      lastPage: last,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('import.pages.setting_title')),
          subtitle: Text(tr('import.pages.setting_help')),
          trailing: DropdownButton<int>(
            key: ValueKey<String>('$keyPrefix-pages-per-import'),
            value: dropdownValue,
            onChanged: (int? value) {
              if (value == null) {
                return;
              }
              if (value == _kCustomChoice) {
                _custom(context);
              } else {
                onChanged(settings.copyWith(pagesPerImport: value));
              }
            },
            items: <DropdownMenuItem<int>>[
              for (final int choice in kPagesPerImportChoices)
                DropdownMenuItem<int>(
                  value: choice,
                  child: Text(pagesPerImportChoiceLabel(choice)),
                ),
              if (custom)
                DropdownMenuItem<int>(
                  value: current,
                  child: Text('${pagesPerImportChoiceLabel(current)} (custom)'),
                ),
              DropdownMenuItem<int>(
                value: _kCustomChoice,
                child: Text(tr('import.pages.choice_custom')),
              ),
              DropdownMenuItem<int>(
                value: 0,
                child: Text(tr('import.pages.choice_all')),
              ),
            ],
          ),
        ),
        Text(
          estimate,
          key: ValueKey<String>('$keyPrefix-pages-estimate'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// Progress text, bar, and the four import controls.
class ImportProgressPanel extends StatelessWidget {
  const ImportProgressPanel({
    super.key,
    required this.position,
    required this.libraryCount,
    required this.pagesPerImport,
    required this.onImportNext,
    required this.onImportAllRemaining,
    required this.onStartOver,
    required this.onJump,
    this.busy = false,
    this.keyPrefix = 'import',
  });

  final ImportPosition? position;
  final int libraryCount;
  final int pagesPerImport;
  final Future<void> Function() onImportNext;
  final Future<void> Function() onImportAllRemaining;
  final Future<void> Function() onStartOver;
  final Future<void> Function(int page) onJump;
  final bool busy;
  final String keyPrefix;

  String _nextLabel() {
    if (pagesPerImport > 0) {
      return tr('import.pages.next_button', <String, String>{
        'value1': '$pagesPerImport',
      });
    }
    final int left = position?.pagesLeft ?? 0;
    return tr('import.pages.next_button', <String, String>{
      'value1': left > 0 ? '$left' : 'all',
    });
  }

  Future<void> _askStartOver(BuildContext context) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('import.pages.start_over')),
        content: Text(tr('import.pages.start_over_confirm')),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('import-start-over-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('import.pages.start_over')),
          ),
        ],
      ),
    );
    if (go == true) {
      await onStartOver();
    }
  }

  Future<void> _askJump(BuildContext context) async {
    final TextEditingController typed = TextEditingController();
    String? error;
    final int? page = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setDialogState) =>
            AlertDialog(
          title: Text(tr('import.pages.jump_title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(tr('import.pages.jump_warning', <String, String>{
                'value1': typed.text.trim().isEmpty ? 'N' : typed.text.trim(),
              })),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey<String>('import-jump-field'),
                controller: typed,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('import.pages.jump_hint'),
                  errorText: error,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('import-jump-go'),
              onPressed: () {
                final int? number = int.tryParse(typed.text.trim());
                if (number == null || number < 1) {
                  setDialogState(() => error = tr('import.pages.jump_error'));
                  return;
                }
                Navigator.of(dialogContext).pop(number);
              },
              child: Text(tr('import.pages.jump_go')),
            ),
          ],
        ),
      ),
    );
    if (page != null) {
      await onJump(page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ImportPosition? pos = position;
    if (pos == null || !pos.started) {
      return const SizedBox.shrink();
    }
    final ThemeData theme = Theme.of(context);
    final String text = importProgressText(pos, libraryCount: libraryCount);
    final double? value = pos.finished
        ? 1.0
        : (pos.totalPages != null && pos.totalPages! > 0
            ? (pos.lastPage / pos.totalPages!).clamp(0.0, 1.0)
            : null);
    final bool pending = pos.hasRemaining;
    return Card(
      key: ValueKey<String>('$keyPrefix-progress'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (pos.finished)
              Text(
                tr('import.pages.finished'),
                key: ValueKey<String>('$keyPrefix-finished'),
                style: theme.textTheme.titleSmall,
              ),
            if (value != null) ...<Widget>[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                key: ValueKey<String>('$keyPrefix-progress-bar'),
                value: value,
              ),
            ],
            const SizedBox(height: 6),
            Text(
              text,
              key: ValueKey<String>('$keyPrefix-progress-text'),
              style: theme.textTheme.bodyMedium,
            ),
            if (pending) ...<Widget>[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (pagesPerImport > 0)
                    FilledButton.icon(
                      key: ValueKey<String>('$keyPrefix-next'),
                      onPressed: busy ? null : onImportNext,
                      icon: const Icon(Icons.download_outlined),
                      label: Text(_nextLabel()),
                    ),
                  OutlinedButton.icon(
                    key: ValueKey<String>('$keyPrefix-all-remaining'),
                    onPressed: busy ? null : onImportAllRemaining,
                    icon: const Icon(Icons.download),
                    label: Text(tr('import.pages.all_remaining')),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  key: ValueKey<String>('$keyPrefix-start-over'),
                  onPressed: busy ? null : () => _askStartOver(context),
                  icon: const Icon(Icons.restart_alt),
                  label: Text(tr('import.pages.start_over')),
                ),
                OutlinedButton.icon(
                  key: ValueKey<String>('$keyPrefix-jump'),
                  onPressed: busy ? null : () => _askJump(context),
                  icon: const Icon(Icons.skip_next_outlined),
                  label: Text(tr('import.pages.jump')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
