/// Where exports and the spreadsheet import live.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';
import 'export_screen.dart';
import 'import_screen.dart';
import '../share/share_screen.dart';

class DataFileScreen extends StatelessWidget {
  const DataFileScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => const DataFileScreen(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    return Scaffold(
      appBar: AppBar(title: const Text('Export and import')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            'Take your library out, or bring in a spreadsheet from your old '
            'tracker.',
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 16),
          Card(
            color: palette.surface,
            child: ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Export my library'),
              subtitle:
                  const Text('CSV, Excel, or a workbook for Google Sheets'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ExportScreen.open(context),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: palette.surface,
            child: ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('Import a spreadsheet'),
              subtitle: const Text(
                  'From an .xlsx tracker. See it first, then choose.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ImportScreen.open(context),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: palette.surface,
            child: ListTile(
              key: const ValueKey<String>('open-share'),
              leading: const Icon(Icons.ios_share),
              title: const Text('Share a list with a friend'),
              subtitle: const Text(
                  'Save a few works as a small file, or open one a friend '
                  'sends. Your notes stay here.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ShareScreen.open(context),
            ),
          ),
        ],
      ),
    );
  }
}
