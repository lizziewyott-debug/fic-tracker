/// Where exports and the spreadsheet import live.
library;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../theme/palettes.dart';
import 'export_screen.dart';
import 'import_screen.dart';
import '../share/share_screen.dart';
import '../../core/i18n/strings.dart';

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
      appBar: AppBar(
          title: Text(tr('screen.export.data.file.screen.export_and_import'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.export.data.file.screen.take_your_library_out_or_bring'),
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 16),
          Card(
            color: palette.surface,
            child: ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title:
                  Text(tr('screen.export.data.file.screen.export_my_library')),
              subtitle: Text(tr(
                  'screen.export.data.file.screen.csv_excel_or_workbook_for_google')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ExportScreen.open(context),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            color: palette.surface,
            child: ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title:
                  Text(tr('screen.export.data.file.screen.import_spreadsheet')),
              subtitle: Text(tr(
                  'screen.export.data.file.screen.from_an_xlsx_tracker_see_it')),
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
              title: Text(
                  tr('screen.export.data.file.screen.share_list_with_friend')),
              subtitle: Text(tr(
                  'screen.export.data.file.screen.save_few_fics_as_small_file')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ShareScreen.open(context),
            ),
          ),
        ],
      ),
    );
  }
}
