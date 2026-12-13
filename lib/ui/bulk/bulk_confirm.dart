/// The summary I see before a batch changes more than a few fics.
///
/// It says what will change, how many fics, and which ones will be skipped and
/// why. Nothing changes until I press the last button.
library;

import 'package:flutter/material.dart';

import '../../core/models/work.dart';
import '../../core/i18n/strings.dart';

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

  String get title => tr('screen.bulk.bulk.confirm.value1_value2_fics',
      <String, String>{'value1': action, 'value2': '$total'});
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
                      ? tr(
                          'screen.bulk.bulk.confirm.fic_tracker_will_change_up_to',
                          <String, String>{
                              'value1': '${request.total}'
                            })
                      : tr(
                          'screen.bulk.bulk.confirm.fic_tracker_will_change_value1_of',
                          <String, String>{
                              'value1': '${request.willChange}',
                              'value2': '${request.total}'
                            }),
                ),
                if (skips.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Text(
                    tr('screen.bulk.bulk.confirm.value1_will_be_skipped',
                        <String, String>{'value1': '${skips.length}'}),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  for (final MapEntry<int, String> skip in skips.take(10))
                    Text(
                      tr('screen.bulk.bulk.bar.value1_value2', <String, String>{
                        'value1': byId[skip.key]?.title ??
                            tr('screen.bulk.bulk.bar.fic'),
                        'value2': skip.value
                      }),
                      style: theme.textTheme.bodySmall,
                    ),
                  if (skips.length > 10)
                    Text(
                      tr('screen.bulk.bulk.confirm.and_value1_more',
                          <String, String>{'value1': '${skips.length - 10}'}),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
                const SizedBox(height: 12),
                Text(
                  request.detail ??
                      tr('screen.bulk.bulk.confirm.you_can_press_undo_afterwards_no'),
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
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('bulk-confirm-go'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(request.total == 1
                ? tr('screen.bulk.bulk.confirm.change_it')
                : tr('screen.bulk.bulk.confirm.change_them')),
          ),
        ],
      );
    },
  );
  return go ?? false;
}
