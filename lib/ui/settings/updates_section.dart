/// The update part of Settings: the switch, the check button and the result.
library;

import 'package:flutter/material.dart';

import '../../core/updates/update_controller.dart';
import '../../core/updates/update_service.dart';
import '../updates/update_prompt.dart';

class UpdatesSection extends StatelessWidget {
  const UpdatesSection({super.key, required this.updates});

  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AnimatedBuilder(
      animation: updates,
      builder: (BuildContext context, Widget? child) {
        final AppRelease? release = updates.available;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Updates come from GitHub. Your library, notes and settings stay '
              'on this device.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: updates.autoCheck,
              onChanged: (bool value) => updates.setAutoCheck(value),
              title: const Text('Check for updates on its own'),
              subtitle: const Text('When the app opens, and once a day.'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const ValueKey<String>('check-updates'),
                  onPressed: updates.checking
                      ? null
                      : () async {
                          final AppRelease? found = await updates.check();
                          if (!context.mounted || found == null) {
                            return;
                          }
                          await showUpdateDialog(context, updates);
                        },
                  icon: const Icon(Icons.system_update_alt, size: 18),
                  label: const Text('Check for Updates'),
                ),
                if (release != null)
                  FilledButton(
                    key: const ValueKey<String>('update-now'),
                    onPressed: () => showUpdateDialog(context, updates),
                    child: Text('Update to ${release.version}'),
                  ),
              ],
            ),
            if (updates.checking) ...<Widget>[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
            if (updates.message != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                updates.message!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
