/// Shows what an import would do, before it does anything.
library;

import 'package:flutter/material.dart';

import '../../core/ficsync/sync_service.dart';

Future<bool?> showSyncPreviewDialog(BuildContext context, SyncPlan plan) {
  final List<WorkChange> changes = <WorkChange>[
    ...plan.missingWorks,
    ...plan.works,
  ];
  return showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Bring in this sync file?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('From: ${plan.deviceName}'),
              const SizedBox(height: 6),
              Text('New works here: ${plan.newCount}'),
              Text('Works to bring up to date: ${plan.changedCount}'),
              Text('Pieces of text changed on both devices: '
                  '${plan.conflictCount}'),
              if (plan.settings.isNotEmpty)
                Text('Shared settings: ${plan.settings.length}'),
              if (plan.files.isNotEmpty)
                Text('Story files in the file: ${plan.files.length}'),
              const SizedBox(height: 10),
              if (changes.isEmpty)
                const Text('This file has nothing new for this device.')
              else
                ...changes.take(12).map(
                      (WorkChange change) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '${change.isNew ? 'New' : 'Changed'}: '
                          '${change.label}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
              if (changes.length > 12)
                Text('...and ${changes.length - 12} more.'),
              const SizedBox(height: 12),
              const Text(
                'A backup is made first. Nothing is sent to AO3, and no work '
                'is ever deleted.',
              ),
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
          onPressed: changes.isEmpty && plan.files.isEmpty
              ? null
              : () => Navigator.of(context).pop(true),
          child: const Text('Import'),
        ),
      ],
    ),
  );
}
