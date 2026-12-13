/// Shows what an import would do, before it does anything.
library;

import 'package:flutter/material.dart';

import '../../core/ficsync/sync_service.dart';
import '../../core/i18n/strings.dart';

Future<bool?> showSyncPreviewDialog(BuildContext context, SyncPlan plan) {
  final List<WorkChange> changes = <WorkChange>[
    ...plan.missingWorks,
    ...plan.works,
  ];
  return showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title:
          Text(tr('screen.sync.sync.preview.dialog.bring_in_this_sync_file')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(tr('screen.sync.sync.preview.dialog.from_value1',
                  <String, String>{'value1': plan.deviceName})),
              const SizedBox(height: 6),
              Text(tr('screen.sync.sync.preview.dialog.new_fics_here_value1',
                  <String, String>{'value1': '${plan.newCount}'})),
              Text(tr(
                  'screen.sync.sync.preview.dialog.fics_to_bring_up_to_date',
                  <String, String>{'value1': '${plan.changedCount}'})),
              Text(tr(
                  'screen.sync.sync.preview.dialog.pieces_of_text_changed_on_both',
                  <String, String>{'value1': '${plan.conflictCount}'})),
              if (plan.settings.isNotEmpty)
                Text(tr(
                    'screen.sync.sync.preview.dialog.shared_settings_value1',
                    <String, String>{'value1': '${plan.settings.length}'})),
              if (plan.files.isNotEmpty)
                Text(tr(
                    'screen.sync.sync.preview.dialog.story_files_in_the_file_value1',
                    <String, String>{'value1': '${plan.files.length}'})),
              const SizedBox(height: 10),
              if (changes.isEmpty)
                Text(tr(
                    'screen.sync.sync.preview.dialog.this_file_has_nothing_new_for'))
              else
                ...changes.take(12).map(
                      (WorkChange change) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          tr(
                              'screen.common.report.widgets.value1_value2',
                              <String, String>{
                                'value1': change.isNew
                                    ? tr('screen.export.import.screen.new')
                                    : tr(
                                        'screen.work.chapter.changes.screen.changed'),
                                'value2': change.label
                              }),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
              if (changes.length > 12)
                Text(tr('screen.sync.sync.preview.dialog.and_value1_more',
                    <String, String>{'value1': '${changes.length - 12}'})),
              const SizedBox(height: 12),
              Text(
                tr('screen.sync.sync.preview.dialog.backup_is_made_first_nothing_is'),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('common.cancel')),
        ),
        FilledButton(
          onPressed: changes.isEmpty && plan.files.isEmpty
              ? null
              : () => Navigator.of(context).pop(true),
          child: Text(tr('help.import.topic')),
        ),
      ],
    ),
  );
}
