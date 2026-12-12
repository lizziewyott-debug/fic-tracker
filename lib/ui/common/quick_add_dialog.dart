/// The quick-add box: paste an AO3 link and add that fic to the library.
///
/// The Windows hotkey and the tray menu open this box. It reads the fic's page
/// through the same one-request-at-a-time queue as every other AO3 request.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/ao3/fetch/page_source.dart';
import '../../core/models/work.dart';
import '../../core/sync/sync_service.dart';

/// Opens the quick-add box over whatever screen is showing.
Future<void> showQuickAddDialog(
  BuildContext context,
  SyncService? sync,
) async {
  final TextEditingController link = TextEditingController();
  final AppScope scope = AppScope.of(context);
  bool busy = false;
  String? problem;
  String? added;

  await showDialog<void>(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          Future<void> add() async {
            final String text = link.text.trim();
            if (text.isEmpty || busy) {
              return;
            }
            if (sync == null) {
              setState(() => problem = 'AO3 is not switched on in this build.');
              return;
            }
            setState(() {
              busy = true;
              problem = null;
            });
            try {
              final Work? work = await sync.addByLink(text);
              if (!context.mounted) {
                return;
              }
              setState(() {
                busy = false;
                if (work == null) {
                  problem = 'AO3 did not give a fic for that link.';
                } else {
                  added = work.title;
                  link.clear();
                  // The list behind the box reloads, so the new fic shows.
                  scope.libraryRevision.value++;
                }
              });
            } on Ao3RateLimited {
              setState(() {
                busy = false;
                problem = 'AO3 asked the app to wait. Try again in a few '
                    'minutes.';
              });
            } on Ao3NeedsSignIn {
              setState(() {
                busy = false;
                problem = 'AO3 needs you to sign in again. Open Settings, '
                    'then "AO3 and sync".';
              });
            } on Object catch (error) {
              setState(() {
                busy = false;
                problem =
                    'The fic could not be added. Try again in a minute.\n\n'
                    'Details: $error';
              });
            }
          }

          return AlertDialog(
            title: const Text('Quick add'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Paste the link to an AO3 fic. It joins your library, and '
                    'nothing on AO3 changes.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('quick-add-link'),
                    controller: link,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'AO3 link',
                      hintText: 'https://archiveofourown.org/works/…',
                    ),
                    onSubmitted: (String _) => add(),
                  ),
                  if (busy) ...<Widget>[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (problem != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      problem!,
                      key: const ValueKey<String>('quick-add-problem'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (added != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      'Added “$added” to your library.',
                      key: const ValueKey<String>('quick-add-added'),
                    ),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              FilledButton(
                key: const ValueKey<String>('quick-add-go'),
                onPressed: busy ? null : add,
                child: const Text('Add'),
              ),
            ],
          );
        },
      );
    },
  );
  link.dispose();
}
