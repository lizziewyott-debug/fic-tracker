/// Reads a .xlsx file with no extra package: the file is a zip of XML parts.
///
/// Only what an import needs is read: the shared strings, the sheet names and
/// the cells of one sheet as plain text.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One row of the sheet, with empty cells kept so the columns line up.
class SheetData {
  const SheetData({required this.names, required this.rows});

  final List<String> names;
  final List<List<String>> rows;
}

/// Reads the workbook. Throws [FormatException] when the file is not a
/// workbook, so the screen can say why.
SheetData readWorkbook(Uint8List bytes, {int sheetIndex = 0}) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Object catch (error) {
    throw FormatException('This file is not an .xlsx workbook: $error');
  }
  String? text(String name) {
    for (final ArchiveFile file in archive.files) {
      if (file.name == name) {
        final List<int>? content = file.content as List<int>?;
        return content == null ? null : utf8.decode(content);
      }
    }
    return null;
  }

  final String? workbook = text('xl/workbook.xml');
  if (workbook == null) {
    throw const FormatException('This file has no workbook part.');
  }
  final List<String> names = <String>[
    for (final RegExpMatch match
        in RegExp(r'<sheet[^>]*name="([^"]*)"').allMatches(workbook))
      _unescape(match.group(1) ?? ''),
  ];

  final List<String> shared = <String>[];
  final String? strings = text('xl/sharedStrings.xml');
  if (strings != null) {
    for (final RegExpMatch match
        in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(strings)) {
      shared.add(_text(match.group(1) ?? ''));
    }
  }

  final String? sheet = text('xl/worksheets/sheet${sheetIndex + 1}.xml');
  if (sheet == null) {
    throw const FormatException('This file has no first sheet.');
  }

  final List<List<String>> rows = <List<String>>[];
  for (final RegExpMatch rowMatch
      in RegExp(r'<row[^>]*>(.*?)</row>', dotAll: true).allMatches(sheet)) {
    final Map<int, String> cells = <int, String>{};
    for (final RegExpMatch cell in RegExp(r'<c ([^>]*)>(.*?)</c>', dotAll: true)
        .allMatches(rowMatch.group(1) ?? '')) {
      final String attrs = cell.group(1) ?? '';
      final String body = cell.group(2) ?? '';
      final RegExpMatch? ref = RegExp(r'r="([A-Z]+)[0-9]+"').firstMatch(attrs);
      if (ref == null) {
        continue;
      }
      final int column = _columnIndex(ref.group(1)!);
      final bool isShared = attrs.contains('t="s"');
      final bool isInline = attrs.contains('t="inlineStr"');
      String value = '';
      if (isInline) {
        value = _text(body);
      } else {
        final RegExpMatch? v =
            RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body);
        final String raw = v?.group(1) ?? '';
        if (isShared) {
          final int? index = int.tryParse(raw.trim());
          value = index != null && index >= 0 && index < shared.length
              ? shared[index]
              : '';
        } else {
          value = _unescape(raw);
        }
      }
      cells[column] = value;
    }
    if (cells.isEmpty) {
      continue;
    }
    final int width = cells.keys.reduce((int a, int b) => a > b ? a : b) + 1;
    rows.add(<String>[
      for (int i = 0; i < width; i++) cells[i] ?? '',
    ]);
  }
  return SheetData(names: names, rows: rows);
}

int _columnIndex(String letters) {
  int value = 0;
  for (final int code in letters.codeUnits) {
    value = value * 26 + (code - 64);
  }
  return value - 1;
}

/// The letters of one cell, with the formatting runs joined.
String _text(String body) {
  final StringBuffer buffer = StringBuffer();
  for (final RegExpMatch match
      in RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(body)) {
    buffer.write(_unescape(match.group(1) ?? ''));
  }
  return buffer.toString();
}

String _unescape(String value) => value
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
