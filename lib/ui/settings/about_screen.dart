/// About Fic Tracker: version, licence, links and the unofficial statement.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';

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
      appBar: AppBar(title: const Text('About Fic Tracker')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('Fic Tracker',
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Version ${scope.appVersion}',
              key: const ValueKey<String>('about-version'),
              style: TextStyle(color: palette.mutedText)),
          const SizedBox(height: 16),
          const Text(
            'An app to keep, read and organize your own AO3 bookmarks on your '
            'own devices. It works offline. Your data stays on your device.',
          ),
          const SizedBox(height: 16),
          const _Line(
            icon: Icons.code,
            title: 'Licence',
            body: 'MIT. You may use, copy and change it.',
          ),
          const _Line(
            icon: Icons.menu_book_outlined,
            title: 'The project',
            body: kRepoUrl,
          ),
          const _Line(
            icon: Icons.feedback_outlined,
            title: 'Report a problem',
            body: '$kRepoUrl/issues',
          ),
          const _Line(
            icon: Icons.new_releases_outlined,
            title: 'Releases',
            body: '$kRepoUrl/releases',
          ),
          const _Line(
            icon: Icons.article_outlined,
            title: 'Third-party notices',
            body:
                'The packages this app uses are listed in THIRD_PARTY_NOTICES '
                'in the project folder.',
          ),
          const SizedBox(height: 20),
          Text(
            'Fic Tracker is unofficial. It is not affiliated with AO3 or the '
            'Organization for Transformative Works. AO3 has no public API; the '
            'app reads and writes one request at a time, at least 5 seconds '
            'apart, and it never deletes a bookmark.',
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
