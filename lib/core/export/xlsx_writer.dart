/// A small .xlsx writer, built by hand so the app needs no extra package.
///
/// An .xlsx file is a zip of XML parts. This writer makes the parts it needs:
/// the workbook, one sheet per tab, a few styles, and links to AO3 pages.
/// Charts cannot be written this way; the sheets hold numbers and formulas so
/// one click in Excel or Sheets makes a chart.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One spreadsheet cell.
class SheetCell {
  const SheetCell.text(this.text, {this.bold = false, this.link})
      : number = null,
        formula = null;

  const SheetCell.number(this.number, {this.bold = false})
      : text = null,
        formula = null,
        link = null;

  const SheetCell.formula(this.formula, {this.bold = false})
      : text = null,
        number = null,
        link = null;

  final String? text;
  final num? number;
  final String? formula;
  final bool bold;

  /// An address this cell points to, such as the work on AO3.
  final String? link;

  bool get isBlank => text == null && number == null && formula == null;
}

/// One tab.
class Sheet {
  Sheet({
    required this.name,
    this.rows = const <List<SheetCell>>[],
    this.freezeHeader = true,
    this.autoFilter = false,
    this.widths = const <double>[],
  });

  final String name;
  final List<List<SheetCell>> rows;
  final bool freezeHeader;
  final bool autoFilter;
  final List<double> widths;
}

/// Builds the .xlsx bytes.
class WorkbookBuilder {
  WorkbookBuilder(this.sheets);

  final List<Sheet> sheets;

  Uint8List build() {
    final Archive archive = Archive();
    void add(String name, String xml) {
      final List<int> bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add('[Content_Types].xml', _contentTypes());
    add('_rels/.rels', _rootRels());
    add('xl/workbook.xml', _workbook());
    add('xl/_rels/workbook.xml.rels', _workbookRels());
    add('xl/styles.xml', _styles());
    for (int i = 0; i < sheets.length; i++) {
      final int number = i + 1;
      add('xl/worksheets/sheet$number.xml', _sheetXml(sheets[i]));
      if (_hasLinks(sheets[i])) {
        add('xl/worksheets/_rels/sheet$number.xml.rels', _sheetRels(sheets[i]));
      }
    }
    final List<int>? bytes = ZipEncoder().encode(archive);
    return Uint8List.fromList(bytes ?? <int>[]);
  }

  bool _hasLinks(Sheet sheet) => sheet.rows
      .any((List<SheetCell> row) => row.any((SheetCell c) => c.link != null));

  String _contentTypes() {
    final StringBuffer overrides = StringBuffer();
    for (int i = 0; i < sheets.length; i++) {
      overrides.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.'
          'spreadsheetml.worksheet+xml"/>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$overrides'
        '</Types>';
  }

  String _rootRels() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  String _workbook() {
    final StringBuffer parts = StringBuffer();
    for (int i = 0; i < sheets.length; i++) {
      parts.write('<sheet name="${_escape(_sheetName(sheets[i].name))}" '
          'sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>$parts</sheets></workbook>';
  }

  /// Excel refuses a tab name over 31 letters, or one of : \ / ? * [ ].
  String _sheetName(String name) {
    String clean = name.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ');
    if (clean.length > 31) {
      clean = clean.substring(0, 31);
    }
    return clean.trim().isEmpty ? 'Sheet' : clean;
  }

  String _workbookRels() {
    final StringBuffer parts = StringBuffer();
    for (int i = 0; i < sheets.length; i++) {
      parts.write('<Relationship Id="rId${i + 1}" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
          'Target="worksheets/sheet${i + 1}.xml"/>');
    }
    parts.write('<Relationship Id="rId${sheets.length + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
        'Target="styles.xml"/>');
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$parts</Relationships>';
  }

  String _styles() => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="3">'
      '<font><sz val="11"/><name val="Calibri"/></font>'
      '<font><b/><sz val="11"/><name val="Calibri"/></font>'
      '<font><u/><sz val="11"/><color rgb="FF0563C1"/><name val="Calibri"/></font>'
      '</fonts>'
      '<fills count="3"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFEDEDED"/><bgColor indexed="64"/></patternFill></fill>'
      '</fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="5">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="0"/>'
      '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  String _sheetXml(Sheet sheet) {
    final int width = sheet.rows.fold<int>(
        0,
        (int most, List<SheetCell> row) =>
            row.length > most ? row.length : most);
    final StringBuffer data = StringBuffer();
    for (int r = 0; r < sheet.rows.length; r++) {
      data.write('<row r="${r + 1}">');
      final List<SheetCell> row = sheet.rows[r];
      for (int c = 0; c < row.length; c++) {
        final SheetCell cell = row[c];
        if (cell.isBlank) {
          continue;
        }
        final String ref = '${_columnName(c)}${r + 1}';
        final int style = cell.link != null
            ? 4
            : cell.bold
                ? 1
                : 0;
        if (cell.formula != null) {
          data.write(
              '<c r="$ref" s="$style"><f>${_escape(cell.formula!)}</f></c>');
        } else if (cell.number != null) {
          data.write('<c r="$ref" s="$style"><v>${cell.number}</v></c>');
        } else {
          data.write('<c r="$ref" s="$style" t="inlineStr">'
              '<is><t xml:space="preserve">${_escape(cell.text!)}</t></is></c>');
        }
      }
      data.write('</row>');
    }

    final StringBuffer cols = StringBuffer();
    if (sheet.widths.isNotEmpty) {
      cols.write('<cols>');
      for (int i = 0; i < sheet.widths.length; i++) {
        cols.write('<col min="${i + 1}" max="${i + 1}" '
            'width="${sheet.widths[i]}" customWidth="1"/>');
      }
      cols.write('</cols>');
    } else if (width > 0) {
      cols.write(
          '<cols><col min="1" max="$width" width="18" customWidth="1"/></cols>');
    }

    final String views = sheet.freezeHeader && sheet.rows.isNotEmpty
        ? '<sheetViews><sheetView workbookViewId="0">'
            '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
            '</sheetView></sheetViews>'
        : '<sheetViews><sheetView workbookViewId="0"/></sheetViews>';

    final String filter = sheet.autoFilter && sheet.rows.isNotEmpty
        ? '<autoFilter ref="A1:${_columnName(width - 1)}${sheet.rows.length}"/>'
        : '';

    final StringBuffer links = StringBuffer();
    if (_hasLinks(sheet)) {
      final StringBuffer items = StringBuffer();
      int id = 1;
      for (int r = 0; r < sheet.rows.length; r++) {
        final List<SheetCell> row = sheet.rows[r];
        for (int c = 0; c < row.length; c++) {
          if (row[c].link == null) {
            continue;
          }
          items.write(
              '<hyperlink ref="${_columnName(c)}${r + 1}" r:id="rId${id++}"/>');
        }
      }
      if (items.isNotEmpty) {
        links.write('<hyperlinks>$items</hyperlinks>');
      }
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '$views$cols<sheetData>$data</sheetData>$filter$links</worksheet>';
  }

  String _sheetRels(Sheet sheet) {
    final StringBuffer items = StringBuffer();
    int id = 1;
    for (final List<SheetCell> row in sheet.rows) {
      for (final SheetCell cell in row) {
        if (cell.link == null) {
          continue;
        }
        items.write('<Relationship Id="rId${id++}" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" '
            'Target="${_escape(cell.link!)}" TargetMode="External"/>');
      }
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$items</Relationships>';
  }
}

String _columnName(int index) {
  int value = index + 1;
  final StringBuffer name = StringBuffer();
  while (value > 0) {
    final int rest = (value - 1) % 26;
    name.write(String.fromCharCode(65 + rest));
    value = (value - 1) ~/ 26;
  }
  return String.fromCharCodes(name.toString().codeUnits.reversed);
}

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
