import 'dart:io';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';

String _dmy(String s) => s.replaceAllMapped(
    RegExp(r'(\d{4})-(\d{2})-(\d{2})'), (m) => '${m[3]}-${m[2]}-${m[1]}');

/// Same look as the website export: title bar, subtitle, grey header, zebra rows, TOTAL row.
Future<void> exportExcel(String title, List<String> headers, List<List<Object?>> rows,
    {Set<int> totals = const {}, String? subtitle, String? from, String? to}) async {
  final book = xl.Excel.createExcel();
  final name = title.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ');
  final sheetName = name.length > 31 ? name.substring(0, 31) : name;
  book.rename(book.getDefaultSheet()!, sheetName);
  final sheet = book[sheetName];
  final side = xl.Border(
      borderStyle: xl.BorderStyle.Thin, borderColorHex: xl.ExcelColor.fromHexString('#D1D5DB'));
  var r = 0;
  void row(List<Object?> values, String bg, String fg, int size,
      {bool bold = false, bool italic = false}) {
    for (var c = 0; c < headers.length; c++) {
      final v = c < values.length ? values[c] : null;
      final cell = sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
      cell.value = v is num ? xl.DoubleCellValue(v.toDouble()) : xl.TextCellValue('${v ?? ''}');
      cell.cellStyle = xl.CellStyle(
        backgroundColorHex: xl.ExcelColor.fromHexString(bg),
        fontColorHex: xl.ExcelColor.fromHexString(fg),
        fontSize: size,
        bold: bold,
        italic: italic,
        leftBorder: side,
        rightBorder: side,
        topBorder: side,
        bottomBorder: side,
      );
    }
    r++;
  }

  void merge() => sheet.merge(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r - 1),
      xl.CellIndex.indexByColumnRow(columnIndex: headers.length - 1, rowIndex: r - 1));

  final today = _dmy(DateTime.now().toString().substring(0, 10));
  row([title], '#374151', '#FFFFFF', 14, bold: true);
  merge();
  row([[if (subtitle != null) subtitle, 'Exported on $today'].join('  |  ')], '#F3F4F6', '#4B5563', 10, italic: true);
  merge();
  row(headers, '#E5E7EB', '#111827', 11, bold: true);
  for (var i = 0; i < rows.length; i++) {
    row(rows[i], i.isOdd ? '#F9FAFB' : '#FFFFFF', '#1F2937', 10);
  }
  if (totals.isNotEmpty) {
    row([
      for (var c = 0; c < headers.length; c++)
        totals.contains(c)
            ? rows.fold<num>(0, (s, x) => s + ((x[c] as num?) ?? 0))
            : (c == 0 ? 'TOTAL' : '')
    ], '#D1D5DB', '#111827', 12, bold: true);
  }
  for (var c = 0; c < headers.length; c++) {
    sheet.setColumnWidth(c, c == 1 ? 40 : 18);
  }

  // Same naming rule as the website: dd-mm-yyyy dates and the export day.
  final f = from == null ? '' : _dmy(from), t = to == null ? '' : _dmy(to);
  final period = f.isNotEmpty && t.isNotEmpty
      ? (f == t ? ' $f' : ' $f to $t')
      : f.isNotEmpty
          ? ' from $f'
          : t.isNotEmpty
              ? ' up to $t'
              : '';
  final file = '${_dmy(name)}$period (exported $today).xlsx';
  if (kIsWeb) {
    book.save(fileName: file); // browser download
    return;
  }
  final bytes = Uint8List.fromList(book.encode()!);
  const mime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  if (Platform.isAndroid) {
    try {
      await const MethodChannel('jegadeesh/downloads')
          .invokeMethod('saveToDownloads', {'name': file, 'mime': mime, 'bytes': bytes});
      return;
    } on PlatformException {
      // fall through to "Save as"
    }
  }
  await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(data: bytes, fileName: file, mimeTypesFilter: const [mime]));
}

/// Puts an Excel button over a loaded list.
Widget withExcel(Widget child, Future<void> Function() onExport) => Stack(children: [
      Positioned.fill(child: child),
      Positioned(
        right: 16,
        bottom: 16,
        child: Builder(
          builder: (context) => FloatingActionButton.extended(
            heroTag: null,
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await onExport();
              } catch (_) {
                messenger.showSnackBar(const SnackBar(
                    content: Text('Could not save the Excel file. Try again.')));
              }
            },
            icon: const Icon(Icons.download),
            label: const Text('Excel'),
          ),
        ),
      ),
    ]);
