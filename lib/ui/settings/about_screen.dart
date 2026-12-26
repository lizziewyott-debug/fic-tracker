/// About Fic Tracker: version, licences, credits, links and privacy.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';
import '../../theme/palettes.dart';
import 'privacy_screen.dart';

const String kRepoUrl = 'https://github.com/lizziewyott-debug/fic-tracker';

/// The pages a person may want, each one a place on GitHub or in this app.
class AboutLink {
  const AboutLink(this.title, this.url);

  final String title;
  final String url;
}

List<AboutLink> aboutLinks() => <AboutLink>[
      AboutLink(tr('screen.settings.about.screen.the_project'), kRepoUrl),
      AboutLink(
          tr('screen.settings.about.screen.releases'), '$kRepoUrl/releases'),
      AboutLink(tr('screen.settings.about.screen.changelog'),
          '$kRepoUrl/blob/main/CHANGELOG.md'),
      AboutLink(tr('screen.settings.about.screen.issue_forms'),
          '$kRepoUrl/issues/new/choose'),
      AboutLink(tr('screen.settings.about.screen.translation_guide'),
          '$kRepoUrl/blob/main/docs/translations.md'),
      AboutLink(tr('screen.settings.about.screen.contributing'),
          '$kRepoUrl/blob/main/CONTRIBUTING.md'),
      AboutLink(tr('screen.settings.about.screen.third_party_notices'),
          '$kRepoUrl/blob/main/THIRD_PARTY_NOTICES.md'),
    ];

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const AboutScreen()));

  Future<void> _copy(BuildContext context, String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('screen.settings.about.screen.link_copied'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppScope scope = AppScope.of(context);
    final AppPalette palette = scope.themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: Text(tr('settings.help.about'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(tr('screen.app.fic_tracker'),
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              tr('screen.settings.about.screen.version_value1',
                  <String, String>{'value1': scope.appVersion}),
              key: const ValueKey<String>('about-version'),
              style: TextStyle(color: palette.mutedText)),
          const SizedBox(height: 16),
          if (scope.portable) ...<Widget>[
            Container(
              key: const ValueKey<String>('about-portable'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.folder_outlined,
                      size: 20,
                      color: Theme.of(context).colorScheme.onPrimaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          tr('about.portable.title'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('about.portable.body',
                              <String, String>{'value1': scope.rootFolder}),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            tr('screen.settings.about.screen.an_app_to_keep_read_and'),
          ),
          const SizedBox(height: 16),
          _Line(
            icon: Icons.code,
            title: tr('screen.settings.about.screen.licence'),
            body: tr('screen.settings.about.screen.mit_you_may_use_copy_and'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.description_outlined),
            title: Text(tr('screen.settings.about.screen.licences')),
            subtitle: Text(
                tr('screen.settings.about.screen.the_packages_this_app_uses')),
            trailing: TextButton(
              key: const ValueKey<String>('about-licences'),
              onPressed: () => showLicensePage(
                context: context,
                applicationName: 'Fic Tracker',
                applicationVersion: scope.appVersion,
                applicationLegalese: tr('screen.settings.about.screen.licence'),
              ),
              child:
                  Text(tr('screen.settings.about.screen.open_source_licences')),
            ),
          ),
          const Divider(height: 24),
          Text(
            tr('screen.settings.about.screen.privacy'),
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(tr('screen.settings.about.screen.privacy_plain')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey<String>('about-privacy'),
            onPressed: () => PrivacyScreen.open(context),
            icon: const Icon(Icons.shield_outlined, size: 18),
            label:
                Text(tr('screen.settings.about.screen.read_the_privacy_page')),
          ),
          const Divider(height: 24),
          for (final AboutLink link in aboutLinks())
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: Text(link.title),
              subtitle: SelectableText(
                link.url,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
              trailing: IconButton(
                tooltip: tr('screen.settings.about.screen.copy_link'),
                icon: const Icon(Icons.content_copy, size: 18),
                onPressed: () => _copy(context, link.url),
              ),
            ),
          const SizedBox(height: 20),
          Text(
            tr('screen.settings.about.screen.fic_tracker_is_unofficial_it_is'),
            style:
                theme.textTheme.bodySmall?.copyWith(color: palette.mutedText),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(title),
        subtitle: SelectableText(body),
      );
}
