/// The summary I see before a batch changes more than a few fics.
///
/// It says what will change, how many fics, and which ones will be skipped and
/// why. Nothing changes until I press the last button.
library;

import 'package:flutter/material.dart';

import '../../core/models/work.dart';

/// Everything the summary needs, in plain words.
class BulkConfirmRequest {
  const BulkConfirmRequest({
    required this.action,
    required this.total,
    this.willChange,
    this.skipped = const <int, String>{},
    this.works = const <Work>[],
    this.detail,
  });

  /// Words for the button, such as "set the reading status to Read for".
  final String action;

  /// How many fics are ticked.
  final int total;

  /// How many will change. Null means "not known until it runs".
  final int? willChange;

  /// Why some fics are left alone, keyed by fic id.
  final Map<int, String> skipped;

  /// The ticked fics, for the titles in the list.
  final List<Work> works;

  /// Extra words, such as "Nothing is sent to AO3."
  final String? detail;

  String get title => '$action $total fics?';
}

/// Shows the summary. True means: go ahead.
Future<bool> showBulkConfirm(
  BuildContext context,
  BulkConfirmRequest request,
) async {
  final Map<int, Work> byId = <int, Work>{
    for (final Work work in request.works)
      if (work.id != null) work.id!: work,
  };
  final List<MapEntry<int, String>> skips = request.skipped.entries.toList();
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final ThemeData theme = Theme.of(dialogContext);
      return AlertDialog(
        title: Text(request.title),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  request.willChange == null
                      ? 'Fic Tracker will change up to ${request.total} fics '
                          'on this device.'
                      : 'Fic Tracker will change ${request.willChange} of '
                          '${request.total} fics on this device.',
                ),
                if (skips.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    '${skips.length} will be skipped:',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  for (final MapEntry<int, String> skip in skips.take(10))
                    Text(
                      '• ${byId[skip.key]?.title ?? 'A fic'}: ${skip.value}',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (skips.length > 10)
                    Text(
                      '…and ${skips.length - 10} more.',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
                const SizedBox(height: 12),
                Text(
                  request.detail ??
                      'You can press Undo afterwards. No fic, bookmark or note '
                          'is deleted.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('bulk-confirm-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('bulk-confirm-go'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(request.total == 1 ? 'Change it' : 'Change them'),
          ),
        ],
      );
    },
  );
  return go ?? false;
}
