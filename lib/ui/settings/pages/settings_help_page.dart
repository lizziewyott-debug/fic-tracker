/// The Settings page "help": Help and safety.
library;

import 'package:flutter/material.dart';

import '../../../app.dart';
import '../settings_widgets.dart';
import 'settings_page_context.dart';

import '../about_screen.dart';
import '../activity_log_screen.dart';
import '../health_check_screen.dart';
import '../privacy_screen.dart';
import '../performance_check_screen.dart';
import '../rollback_screen.dart';
import '../safe_mode_screen.dart';
import '../safety_screen.dart';
import '../updates_section.dart';
import '../../updates/whats_new_screen.dart';
import '../../export/notes_export_screen.dart';
import '../../help/help_screen.dart';
import '../../../core/i18n/strings.dart';

/// The Help and safety page of Settings.
List<Widget> settingsHelpPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  return <Widget>[
    SettingsCard(
      title: tr('settings.help.title'),
      children: <Widget>[
        Text(
          tr('screen.settings.pages.settings.help.page.short_answers_inside_the_app_what'),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('open-help'),
              onPressed: () => HelpScreen.open(context),
              icon: const Icon(Icons.help_outline, size: 18),
              label: Text(tr('help.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-privacy'),
              onPressed: () => PrivacyScreen.open(context),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: Text(tr('help.privacy.topic')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-health-check'),
              onPressed: () => HealthCheckScreen.open(context),
              icon: const Icon(Icons.health_and_safety_outlined, size: 18),
              label: Text(tr('settings.help.health')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-safety'),
              onPressed: () => SafetyScreen.open(context),
              icon: const Icon(Icons.visibility_off_outlined, size: 18),
              label: Text(tr('settings.help.safety')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-notes-export'),
              onPressed: () => NotesExportScreen.open(context),
              icon: const Icon(Icons.ios_share, size: 18),
              label: Text(tr(
                  'screen.export.notes.export.screen.export_notes_and_highlights')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-activity-log'),
              onPressed: () => ActivityLogScreen.open(context),
              icon: const Icon(Icons.history, size: 18),
              label:
                  Text(tr('screen.settings.activity.log.screen.activity_log')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-safe-mode'),
              onPressed: () => SafeModeScreen.open(context),
              icon: const Icon(Icons.health_and_safety_outlined, size: 18),
              label: Text(tr('screen.settings.safe.mode.screen.safe_mode')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-whats-new'),
              onPressed: () => WhatsNewScreen.open(context),
              icon: const Icon(Icons.new_releases_outlined, size: 18),
              label: Text(tr('whats_new.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-rollback'),
              onPressed: () => RollbackScreen.open(context),
              icon: const Icon(Icons.undo, size: 18),
              label: Text(tr('rollback.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-performance-check'),
              onPressed: () => PerformanceCheckScreen.open(context),
              icon: const Icon(Icons.speed, size: 18),
              label: Text(tr('performance.title')),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-about'),
              onPressed: () => AboutScreen.open(context),
              icon: const Icon(Icons.info_outline, size: 18),
              label: Text(tr('settings.help.about')),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    if (scope.updates != null)
      SettingsCard(
        title: tr('settings.updates.title'),
        children: <Widget>[
          UpdatesSection(updates: scope.updates!),
        ],
      ),
    if (scope.updates != null) const SizedBox(height: 16),
    SettingsCard(
      title: tr('settings.about.title'),
      children: <Widget>[
        InfoRow(
            icon: Icons.info_outline,
            label: tr(
                'screen.settings.pages.settings.help.page.fic_tracker_value1',
                <String, String>{'value1': scope.appVersion})),
        InfoRow(
          icon: Icons.lock_outline,
          label: tr(
              'screen.settings.pages.settings.help.page.your_library_and_settings_stay_on'),
        ),
        InfoRow(
          icon: Icons.favorite_border,
          label: tr(
              'screen.settings.pages.settings.help.page.fic_tracker_is_unofficial_and_is'),
        ),
      ],
    ),
  ];
}
