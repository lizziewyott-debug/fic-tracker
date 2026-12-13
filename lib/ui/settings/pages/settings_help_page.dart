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
import '../safe_mode_screen.dart';
import '../safety_screen.dart';
import '../updates_section.dart';
import '../../export/notes_export_screen.dart';
import '../../help/help_screen.dart';

/// The Help and safety page of Settings.
List<Widget> settingsHelpPage(SettingsPageContext c) {
  final BuildContext context = c.context;
  final AppScope scope = c.scope;
  return <Widget>[
    SettingsCard(
      title: 'Help and safety',
      children: <Widget>[
        const Text(
          'Short answers inside the app, what is kept on this device, a '
          'self-test, hiding fics, and what this app never does.',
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
              label: const Text('Help'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-privacy'),
              onPressed: () => PrivacyScreen.open(context),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: const Text('Privacy'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-health-check'),
              onPressed: () => HealthCheckScreen.open(context),
              icon: const Icon(Icons.health_and_safety_outlined, size: 18),
              label: const Text('Health check'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-safety'),
              onPressed: () => SafetyScreen.open(context),
              icon: const Icon(Icons.visibility_off_outlined, size: 18),
              label: const Text('Hiding and spoilers'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-notes-export'),
              onPressed: () => NotesExportScreen.open(context),
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Export notes and highlights'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-activity-log'),
              onPressed: () => ActivityLogScreen.open(context),
              icon: const Icon(Icons.history, size: 18),
              label: const Text('Activity log'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-safe-mode'),
              onPressed: () => SafeModeScreen.open(context),
              icon: const Icon(Icons.health_and_safety_outlined, size: 18),
              label: const Text('Safe mode'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('open-about'),
              onPressed: () => AboutScreen.open(context),
              icon: const Icon(Icons.info_outline, size: 18),
              label: const Text('About Fic Tracker'),
            ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    if (scope.updates != null)
      SettingsCard(
        title: 'Updates',
        children: <Widget>[
          UpdatesSection(updates: scope.updates!),
        ],
      ),
    if (scope.updates != null) const SizedBox(height: 16),
    SettingsCard(
      title: 'About',
      children: <Widget>[
        InfoRow(
            icon: Icons.info_outline, label: 'Fic Tracker ${scope.appVersion}'),
        const InfoRow(
          icon: Icons.lock_outline,
          label: 'Your library and settings stay on this device. Fic '
              'Tracker reads AO3 only when you import or sync, one '
              'request at a time, at least 5 seconds apart, and never '
              'changes anything on AO3.',
        ),
        const InfoRow(
          icon: Icons.favorite_border,
          label: 'Fic Tracker is unofficial and is not affiliated with AO3 '
              'or the Organization for Transformative Works.',
        ),
      ],
    ),
  ];
}
