/// Shared dialogs for bookmark tag changes: a before-and-after preview, a
/// live-test picker and the "test worked" question.
library;

import 'package:flutter/material.dart';

import '../../core/models/work.dart';

/// One line of a before-and-after preview.
class BookmarkTagPreviewRow {
  const BookmarkTagPreviewRow({
    required this.title,
    required this.before,
    required this.after,
  });

  final String title;
  final String before;
  final String after;
}

/// Shows what will change on AO3 before anything is sent.
class BookmarkTagPreviewDialog extends StatelessWidget {
  const BookmarkTagPreviewDialog({
    super.key,
    required this.rows,
    required this.title,
    required this.intro,
    required this.beforeLabel,
    required this.afterLabel,
    required this.moreLabel,
    required this.note,
    required this.cancelLabel,
    required this.saveLabel,
    this.cancelKey,
    this.saveKey,
  });

  final List<BookmarkTagPreviewRow> rows;
  final String title;
  final String intro;
  final String Function(String tags) beforeLabel;
  final String Function(String tags) afterLabel;
  final String Function(int count) moreLabel;
  final String note;
  final String cancelLabel;
  final String saveLabel;
  final Key? cancelKey;
  final Key? saveKey;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(intro),
              const SizedBox(height: 8),
              for (final BookmarkTagPreviewRow row
                  in rows.take(20)) ...<Widget>[
                Text(row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium),
                Text(
                  beforeLabel(row.before),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  afterLabel(row.after),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
                const SizedBox(height: 8),
              ],
              if (rows.length > 20)
                Text(moreLabel(rows.length - 20),
                    style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Text(note, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: cancelKey,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          key: saveKey,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(saveLabel),
        ),
      ],
    );
  }
}

/// Asks me to pick one bookmark for a live test.
Future<Work?> showBookmarkTagTestPicker({
  required BuildContext context,
  required List<Work> works,
  required String title,
  required String intro,
  required String cancelLabel,
  required String Function(Work work) subtitleFor,
  Key? Function(Work work)? keyFor,
  Key? cancelKey,
}) {
  return showDialog<Work>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(intro),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final Work work in works)
                    ListTile(
                      key: keyFor?.call(work),
                      dense: true,
                      title: Text(work.title,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        subtitleFor(work),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).pop(work),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: cancelKey,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(cancelLabel),
        ),
      ],
    ),
  );
}

/// Says the test worked and asks whether to send the rest.
Future<bool?> showBookmarkTestWorkedDialog({
  required BuildContext context,
  required String title,
  required String content,
  required String stopLabel,
  required String continueLabel,
  Key? stopKey,
  Key? continueKey,
}) {
  return showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: <Widget>[
        TextButton(
          key: stopKey,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(stopLabel),
        ),
        FilledButton(
          key: continueKey,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(continueLabel),
        ),
      ],
    ),
  );
}
