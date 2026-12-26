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
import '../../core/i18n/strings.dart';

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
              setState(() => problem = tr(
                  'screen.common.quick.add.dialog.ao3_is_not_switched_on_in'));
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
                  problem = tr(
                      'screen.common.quick.add.dialog.ao3_did_not_give_fic_for');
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
                problem = tr(
                    'screen.common.quick.add.dialog.ao3_asked_the_app_to_wait');
              });
            } on Ao3NeedsSignIn {
              setState(() {
                busy = false;
                problem = tr(
                    'screen.common.quick.add.dialog.ao3_needs_you_to_sign_in');
              });
            } on Object catch (error) {
              setState(() {
                busy = false;
                problem = tr(
                    'screen.common.quick.add.dialog.the_fic_could_not_be_added',
                    <String, String>{'value1': describeProblem(error).message});
              });
            }
          }

          return AlertDialog(
            title: Text(tr('screen.common.quick.add.dialog.quick_add')),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    tr('screen.common.quick.add.dialog.paste_the_link_to_an_ao3'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('quick-add-link'),
                    controller: link,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: tr('screen.common.quick.add.dialog.ao3_link'),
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
                      tr('screen.common.quick.add.dialog.added_value1_to_your_library',
                          <String, String>{'value1': '$added'}),
                      key: const ValueKey<String>('quick-add-added'),
                    ),
                  ],
                ],
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('common.close')),
              ),
              FilledButton(
                key: const ValueKey<String>('quick-add-go'),
                onPressed: busy ? null : add,
                child: Text(tr('screen.common.quick.add.dialog.add')),
              ),
            ],
          );
        },
      );
    },
  );
  link.dispose();
}
