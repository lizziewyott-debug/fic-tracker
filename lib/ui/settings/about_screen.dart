/// About Fic Tracker: version, licence, links and the unofficial statement.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';
import '../../core/i18n/strings.dart';

const String kRepoUrl = 'https://github.com/lizziewyott-debug/fic-tracker';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (BuildContext _) => const AboutScreen()));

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
          Text(
            tr('screen.settings.about.screen.an_app_to_keep_read_and'),
          ),
          const SizedBox(height: 16),
          _Line(
            icon: Icons.code,
            title: tr('screen.settings.about.screen.licence'),
            body: tr('screen.settings.about.screen.mit_you_may_use_copy_and'),
          ),
          _Line(
            icon: Icons.menu_book_outlined,
            title: tr('screen.settings.about.screen.the_project'),
            body: kRepoUrl,
          ),
          _Line(
            icon: Icons.feedback_outlined,
            title: tr('screen.settings.about.screen.report_problem'),
            body: '$kRepoUrl/issues',
          ),
          _Line(
            icon: Icons.new_releases_outlined,
            title: tr('screen.settings.about.screen.releases'),
            body: '$kRepoUrl/releases',
          ),
          _Line(
            icon: Icons.article_outlined,
            title: tr('screen.settings.about.screen.third_party_notices'),
            body: tr(
                'screen.settings.about.screen.the_packages_this_app_uses_are'),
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
