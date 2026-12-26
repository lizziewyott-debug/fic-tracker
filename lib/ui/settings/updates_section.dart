/// The update part of Settings: the switch, the check button and the result.
library;

import 'package:flutter/material.dart';

import '../../core/updates/update_controller.dart';
import '../../core/updates/update_service.dart';
import '../../core/i18n/strings.dart';
import '../common/problem_notice.dart';
import '../updates/update_prompt.dart';
import '../updates/whats_new_screen.dart';
import 'rollback_screen.dart';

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
              tr('screen.settings.updates.section.updates_come_from_github_your_library'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: updates.autoCheck,
              onChanged: (bool value) => updates.setAutoCheck(value),
              title: Text(tr(
                  'screen.settings.updates.section.check_for_updates_on_its_own')),
              subtitle: Text(tr(
                  'screen.settings.updates.section.when_the_app_opens_and_once')),
            ),
            SwitchListTile(
              key: const ValueKey<String>('beta-switch'),
              contentPadding: EdgeInsets.zero,
              value: updates.beta,
              onChanged: (bool value) => updates.setBeta(value),
              title: Text(tr('screen.settings.updates.section.beta_versions')),
              subtitle: Text(tr(
                  'screen.settings.updates.section.offer_pre_release_versions')),
            ),
            if (release != null && release.isBeta)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  tr('screen.settings.updates.section.this_is_a_pre_release'),
                  key: const ValueKey<String>('update-prerelease'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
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
                  label: Text(
                      tr('screen.settings.updates.section.check_for_updates')),
                ),
                if (release != null)
                  FilledButton(
                    key: const ValueKey<String>('update-now'),
                    onPressed: () => showUpdateDialog(context, updates),
                    child: Text(tr(
                        'screen.settings.updates.section.update_to_value1',
                        <String, String>{'value1': release.version})),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('whats-new-button'),
                  onPressed: () => WhatsNewScreen.open(context),
                  icon: const Icon(Icons.new_releases_outlined, size: 18),
                  label: Text(tr('whats_new.title')),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('rollback-button'),
                  onPressed: () => RollbackScreen.open(context),
                  icon: const Icon(Icons.undo, size: 18),
                  label: Text(tr('rollback.title')),
                ),
              ],
            ),
            if (updates.checking) ...<Widget>[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
            if (updates.message != null && updates.failed) ...<Widget>[
              const SizedBox(height: 10),
              ProblemNotice(
                key: const ValueKey<String>('update-problem'),
                problem: PlainProblem(
                  whatHappened: updates.message!,
                  whatIsSafe: tr('error.safe.update'),
                  whatToTry: tr('error.try.connection'),
                ),
                doing: tr('error.action.update'),
              ),
            ] else if (updates.message != null) ...<Widget>[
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
