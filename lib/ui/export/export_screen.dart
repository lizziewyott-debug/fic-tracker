/// CSV, Excel and Google Sheets exports, with a preview before the file is
/// written.
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/export/csv_export.dart';
import '../../core/export/export_rows.dart';
import '../../core/export/sheets_export.dart';
import '../../core/export/xlsx_writer.dart';
import '../../core/main_screens/challenges.dart';
import '../../core/models/work.dart';
import '../../core/reviews/review_export.dart';
import '../../core/reviews/work_review.dart';
import '../../theme/palettes.dart';
import '../downloads/folder_picker.dart';
import '../../core/i18n/strings.dart';

enum ExportKind { csv, reviews, challenges, excel, sheets }

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
            builder: (BuildContext _) => const ExportScreen()),
      );

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  bool _busy = false;
  String? _status;
  String? _error;
  List<Work> _works = const <Work>[];
  Map<int, WorkReview> _reviews = const <int, WorkReview>{};
  List<ReviewCategory> _categories = kBuiltInReviewCategories;
  List<ReadingChallenge> _challenges = const <ReadingChallenge>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_works.isEmpty) {
      _load();
    }
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final List<Work> works = await scope.workDao.all();
    final Map<int, WorkReview> reviews =
        await ReviewStore(scope.settingsDao).all();
    final List<ReviewCategory> categories =
        await ReviewCategoryStore(scope.settingsDao).all();
    final List<ReadingChallenge> challenges =
        await ChallengesStore(scope.settingsDao).all();
    if (!mounted) {
      return;
    }
    setState(() {
      _works = works;
      _reviews = reviews;
      _categories = categories;
      _challenges = challenges;
    });
  }

  String _name(ExportKind kind, DateTime now) {
    final String day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    switch (kind) {
      case ExportKind.csv:
        return 'fic-tracker-$day.csv';
      case ExportKind.reviews:
        return 'fic-tracker-reviews-$day.csv';
      case ExportKind.challenges:
        return 'fic-tracker-challenges-$day.csv';
      case ExportKind.excel:
        return 'fic-tracker-$day.xlsx';
      case ExportKind.sheets:
        return 'fic-tracker-for-google-sheets-$day.xlsx';
    }
  }

  Future<void> _export(ExportKind kind) async {
    final AppScope scope = AppScope.of(context);
    final String? folder = await pickWritableFolder(
      context,
      title: tr('screen.export.export.screen.where_should_the_file_go'),
      refusal:
          tr('screen.export.export.screen.that_folder_cannot_be_written_to'),
    );
    if (folder == null || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      final String name = _name(kind, DateTime.now());
      final String path = tr(
          'screen.export.export.screen.value1_value2_value3', <String, String>{
        'value1': folder,
        'value2': Platform.pathSeparator,
        'value3': name
      });
      final File file = File(path);
      switch (kind) {
        case ExportKind.csv:
          await file.writeAsString(
              csvFor(_works, reviews: _reviews, categories: _categories));
        case ExportKind.reviews:
          await file.writeAsString(
            reviewsCsv(reviewEntries(_works, _reviews),
                categories: _categories),
          );
        case ExportKind.challenges:
          await file.writeAsString(
            challengesCsv(challengeProgress(_challenges, _works)),
          );
        case ExportKind.excel:
          await file.writeAsBytes(_excelBytes());
        case ExportKind.sheets:
          final int? goal = await scope.settingsDao
              .readInt('looking.word_goal')
              .then((int? value) => value);
          await file.writeAsBytes(buildSheetsWorkbook(
            _works,
            wordGoal: goal ?? 1200000,
          ));
      }
      final int size = await file.length();
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _status = tr(
            'screen.export.export.screen.saved_value1_value2_value3',
            <String, String>{
              'value1': name,
              'value2': _size(size),
              'value3': path
            });
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
        _error = tr('screen.export.export.screen.the_file_could_not_be_written',
            <String, String>{'value1': describeProblem(error).message});
      });
    }
  }

  List<int> _excelBytes() {
    return WorkbookBuilder(<Sheet>[
      Sheet(
        name: tr('screen.app.library'),
        autoFilter: true,
        widths: <double>[
          40,
          22,
          30,
          20,
          26,
          26,
          26,
          30,
          14,
          10,
          26,
          20,
          14,
          14,
          40
        ],
        rows: <List<SheetCell>>[
          <SheetCell>[
            for (final String header in kExportHeaders)
              SheetCell.text(header, bold: true),
          ],
          for (final List<ExportCell> row
              in exportRows(_works, reviews: _reviews, categories: _categories))
            <SheetCell>[
              for (final ExportCell cell in row)
                if (cell.number != null)
                  SheetCell.number(cell.number!)
                else if (cell.text != null && cell.text!.startsWith('http'))
                  SheetCell.text(cell.text!, link: cell.text)
                else
                  SheetCell.text(cell.text ?? ''),
            ],
        ],
      ),
    ]).build();
  }

  String _size(int bytes) {
    if (bytes < 1024) {
      return tr('screen.export.export.screen.value1_bytes',
          <String, String>{'value1': '$bytes'});
    }
    if (bytes < 1024 * 1024) {
      return tr('screen.export.export.screen.value1_kb',
          <String, String>{'value1': (bytes / 1024).toStringAsFixed(0)});
    }
    return tr('screen.export.export.screen.value1_mb',
        <String, String>{'value1': (bytes / (1024 * 1024)).toStringAsFixed(1)});
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final AppPalette palette =
        AppScope.of(context).themes.paletteFor(theme.brightness);
    final List<List<ExportCell>> rows =
        exportRows(_works, reviews: _reviews, categories: _categories);
    return Scaffold(
      appBar: AppBar(
          title: Text(tr('screen.export.data.file.screen.export_my_library'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.export.export.screen.value1_fics_every_field_is_included',
                <String, String>{'value1': '${_works.length}'}),
            style:
                theme.textTheme.bodyMedium?.copyWith(color: palette.mutedText),
          ),
          const SizedBox(height: 12),
          _button(
            tr('screen.export.export.screen.export_csv'),
            tr('screen.export.export.screen.one_table_opens_in_excel_or'),
            ExportKind.csv,
            palette,
          ),
          _button(
            tr('screen.export.export.screen.export_my_reviews'),
            tr('screen.export.export.screen.one_csv_table_of_the_reviews'),
            ExportKind.reviews,
            palette,
          ),
          _button(
            tr('screen.export.export.screen.export_my_challenges'),
            tr('screen.export.export.screen.one_csv_table_of_the_challenges'),
            ExportKind.challenges,
            palette,
          ),
          _button(
            tr('screen.export.export.screen.export_excel'),
            tr('screen.export.export.screen.workbook_with_library_tab_colours_and'),
            ExportKind.excel,
            palette,
          ),
          _button(
            tr('screen.export.export.screen.export_for_google_sheets'),
            tr('screen.export.export.screen.eight_tabs_dashboard_story_log_currently'),
            ExportKind.sheets,
            palette,
          ),
          if (_busy) ...<Widget>[
            const SizedBox(height: 12),
            LinearProgressIndicator(
                semanticsLabel:
                    tr('screen.export.export.screen.writing_the_file')),
          ],
          if (_status != null) ...<Widget>[
            const SizedBox(height: 12),
            SelectableText(_status!,
                style:
                    theme.textTheme.bodyMedium?.copyWith(color: palette.text)),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Text(_error!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                )),
          ],
          const SizedBox(height: 20),
          Text(tr('screen.export.export.screen.first_rows'),
              style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: <DataColumn>[
                for (final String header in kExportHeaders.take(6))
                  DataColumn(label: Text(header)),
              ],
              rows: <DataRow>[
                for (final List<ExportCell> row in rows.take(5))
                  DataRow(
                    cells: <DataCell>[
                      for (final ExportCell cell in row.take(6))
                        DataCell(Text(
                          cell.number?.toString() ?? cell.text ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(
    String title,
    String subtitle,
    ExportKind kind,
    AppPalette palette,
  ) {
    return Card(
      color: palette.surface,
      child: ListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.save_alt),
        onTap: _busy ? null : () => _export(kind),
      ),
    );
  }
}
