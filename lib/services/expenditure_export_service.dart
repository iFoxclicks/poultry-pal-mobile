import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Rect;
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../utils/parsing.dart';

/// Builds the same grey-themed workbook as the web Expenditure page
/// (Expenses / By Head / Summary sheets) from the rows currently shown
/// on screen, then shares it (mobile) or downloads it (web).
class ExpenditureExportService {
  static const _channel = MethodChannel('jegadeesh/downloads');

  // Same palette as the web export.
  static const _titleBg = '#374151';
  static const _titleFg = '#FFFFFF';
  static const _subtitleBg = '#F3F4F6';
  static const _subtitleFg = '#4B5563';
  static const _headerBg = '#E5E7EB';
  static const _headerFg = '#111827';
  static const _zebraBg = '#F9FAFB';
  static const _totalBg = '#D1D5DB';
  static const _bodyFg = '#1F2937';
  static const _borderHex = '#D1D5DB';

  static final _moneyFmt = NumFormat.custom(formatCode: '#,##0.00');

  static Border get _border => Border(
        borderStyle: BorderStyle.Thin,
        borderColorHex: ExcelColor.fromHexString(_borderHex),
      );

  static String _day(String raw) {
    final d = parseAppDate(raw);
    return d == null ? raw : DateFormat('dd-MM-yyyy').format(d);
  }

  static double _r2(double v) => double.parse(v.toStringAsFixed(2));

  static CellStyle _style({
    String? bg,
    required String fg,
    bool bold = false,
    bool italic = false,
    int size = 10,
    HorizontalAlign align = HorizontalAlign.Left,
    bool wrap = false,
    bool money = false,
  }) {
    return CellStyle(
      backgroundColorHex:
          bg == null ? ExcelColor.none : ExcelColor.fromHexString(bg),
      fontColorHex: ExcelColor.fromHexString(fg),
      bold: bold,
      italic: italic,
      fontSize: size,
      horizontalAlign: align,
      verticalAlign: VerticalAlign.Center,
      textWrapping: wrap ? TextWrapping.WrapText : null,
      numberFormat: money ? _moneyFmt : NumFormat.standard_0,
      leftBorder: _border,
      rightBorder: _border,
      topBorder: _border,
      bottomBorder: _border,
    );
  }

  static void _put(Sheet sh, int c, int r, Object? v, CellStyle style) {
    final cell =
        sh.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r));
    if (v is int) {
      cell.value = IntCellValue(v);
    } else if (v is double) {
      cell.value = DoubleCellValue(v);
    } else {
      cell.value = TextCellValue(v?.toString() ?? '');
    }
    cell.cellStyle = style;
  }

  /// Generic styled table: title band, subtitle band, spacer, header,
  /// zebra body rows and an optional totals row.
  static void _buildSheet(
    Sheet sh, {
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<double> widths,
    required List<HorizontalAlign> aligns,
    required List<List<Object?>> rows,
    Set<int> moneyCols = const {},
    List<Object?>? totals,
  }) {
    final n = headers.length;
    for (var c = 0; c < n; c++) {
      sh.setColumnWidth(c, widths[c]);
    }

    for (var c = 0; c < n; c++) {
      _put(sh, c, 0, c == 0 ? title : '',
          _style(bg: _titleBg, fg: _titleFg, bold: true, size: 14));
      _put(sh, c, 1, c == 0 ? subtitle : '',
          _style(bg: _subtitleBg, fg: _subtitleFg, italic: true));
    }
    sh.merge(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        CellIndex.indexByColumnRow(columnIndex: n - 1, rowIndex: 0));
    sh.merge(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        CellIndex.indexByColumnRow(columnIndex: n - 1, rowIndex: 1));
    sh.setRowHeight(0, 26);
    sh.setRowHeight(1, 18);
    sh.setRowHeight(2, 6);
    sh.setRowHeight(3, 22);

    for (var c = 0; c < n; c++) {
      _put(sh, c, 3, headers[c],
          _style(bg: _headerBg, fg: _headerFg, bold: true, size: 11, align: aligns[c], wrap: true));
    }

    for (var i = 0; i < rows.length; i++) {
      final zebra = i % 2 == 1;
      for (var c = 0; c < n; c++) {
        _put(sh, c, 4 + i, rows[i][c],
            _style(bg: zebra ? _zebraBg : null, fg: _bodyFg, align: aligns[c], money: moneyCols.contains(c)));
      }
    }

    if (totals != null) {
      final r = 4 + rows.length;
      for (var c = 0; c < n; c++) {
        _put(sh, c, r, totals[c] ?? '',
            _style(bg: _totalBg, fg: _headerFg, bold: true, size: 11, align: aligns[c], money: moneyCols.contains(c)));
      }
    }
  }

  /// [filterSummary] e.g. "Date: 01-10-2026 to 30-10-2026  •  Head: Fuel".
  ///
  /// [share] false (default) = save the file to the device (system "Save as"
  /// dialog on mobile, browser download on web). true = open the share sheet.
  /// Returns false if the user cancelled the save dialog.
  static Future<bool> exportAndShare(
    List<Expenditure> list, {
    required String filterSummary,
    required String Function(Expenditure) accountNameOf,
    bool share = false,
    Rect? shareOrigin,
  }) async {
    final excel = Excel.createExcel();
    final defaultName = excel.getDefaultSheet() ?? 'Sheet1';
    final exported = DateFormat('dd-MM-yyyy').format(DateTime.now());
    final subtitle = '$filterSummary  •  Exported: $exported';

    final total = list.fold<double>(0, (s, e) => s + e.amount);
    final wholesale =
        list.where((e) => e.isWholesale).fold<double>(0, (s, e) => s + e.amount);
    final retail = total - wholesale;

    // ── Sheet 1: Expenses ──
    excel.rename(defaultName, 'Expenses');
    _buildSheet(
      excel['Expenses'],
      title: 'Expenditure Report',
      subtitle: '$subtitle  •  ${list.length} entr${list.length == 1 ? 'y' : 'ies'}',
      headers: const ['Date', 'Head', 'Vendor', 'Bill No', 'Amount (₹)', 'Mode', 'Account', 'Type', 'Notes'],
      widths: const [14, 22, 22, 16, 16, 12, 22, 12, 32],
      aligns: const [
        HorizontalAlign.Left, HorizontalAlign.Left, HorizontalAlign.Left,
        HorizontalAlign.Left, HorizontalAlign.Right, HorizontalAlign.Left,
        HorizontalAlign.Left, HorizontalAlign.Center, HorizontalAlign.Left,
      ],
      moneyCols: const {4},
      rows: [
        for (final e in list)
          [
            _day(e.dayKey),
            e.head,
            e.vendor.isEmpty ? '—' : e.vendor,
            e.billNo.isEmpty ? '—' : e.billNo,
            _r2(e.amount),
            e.mode,
            accountNameOf(e).isEmpty ? '—' : accountNameOf(e),
            e.isWholesale ? 'Wholesale' : 'Retail',
            e.notes,
          ],
      ],
      totals: ['TOTAL', '', '', '', _r2(total), '', '', '', ''],
    );

    // ── Sheet 2: By Head ──
    final byHead = <String, List<double>>{}; // [count, wholesale, retail]
    for (final e in list) {
      final k = e.head.isEmpty ? '—' : e.head;
      final v = byHead.putIfAbsent(k, () => [0, 0, 0]);
      v[0] += 1;
      if (e.isWholesale) {
        v[1] += e.amount;
      } else {
        v[2] += e.amount;
      }
    }
    final heads = byHead.entries.toList()
      ..sort((a, b) => (b.value[1] + b.value[2]).compareTo(a.value[1] + a.value[2]));
    _buildSheet(
      excel['By Head'],
      title: 'Expenditure — By Head',
      subtitle: '${heads.length} head(s)',
      headers: const ['Head', 'Entries', 'Wholesale (₹)', 'Retail (₹)', 'Total (₹)'],
      widths: const [24, 12, 18, 16, 16],
      aligns: const [
        HorizontalAlign.Left, HorizontalAlign.Right, HorizontalAlign.Right,
        HorizontalAlign.Right, HorizontalAlign.Right,
      ],
      moneyCols: const {2, 3, 4},
      rows: [
        for (final h in heads)
          [h.key, h.value[0].toInt(), _r2(h.value[1]), _r2(h.value[2]), _r2(h.value[1] + h.value[2])],
      ],
      totals: [
        'TOTAL',
        list.length,
        _r2(wholesale),
        _r2(retail),
        _r2(total),
      ],
    );

    // ── Sheet 3: Summary ──
    _buildSheet(
      excel['Summary'],
      title: 'Expenditure — Summary',
      subtitle: subtitle,
      headers: const ['Metric', 'Value'],
      widths: const [28, 20],
      aligns: const [HorizontalAlign.Left, HorizontalAlign.Right],
      moneyCols: const {},
      rows: [
        ['Total Entries', list.length],
        ['Total Amount (₹)', _r2(total)],
        ['Wholesale Total (₹)', _r2(wholesale)],
        ['Retail Total (₹)', _r2(retail)],
      ],
    );

    excel.setDefaultSheet('Expenses');
    final bytes = excel.save();
    if (bytes == null) throw Exception('Could not build the Excel file');

    final stamp = DateFormat('dd-MM-yyyy').format(DateTime.now());
    return saveWorkbook(
      bytes,
      'Expenditure (exported $stamp).xlsx',
      share: share,
      shareOrigin: shareOrigin,
    );
  }

  /// Saves an .xlsx to Downloads (or opens the share sheet when [share]).
  static Future<bool> saveWorkbook(
    List<int> bytes,
    String name, {
    bool share = false,
    Rect? shareOrigin,
  }) async {
    const mime =
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

    if (kIsWeb) {
      await XFile.fromData(Uint8List.fromList(bytes), mimeType: mime, name: name)
          .saveTo(name);
      return true;
    }

    if (share) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: mime, name: name)],
        text: 'Expenditure report',
        sharePositionOrigin: shareOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
      );
      return true;
    }

    // Android: save straight into Downloads + "Download complete"
    // notification (tap to open), just like Chrome.
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('saveToDownloads', {
          'name': name,
          'mime': mime,
          'bytes': Uint8List.fromList(bytes),
        });
        return true;
      } on PlatformException {
        // fall through to the "Save as" dialog
      }
    }

    // iOS / fallback: let the user pick where to save.
    final saved = await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(
        data: Uint8List.fromList(bytes),
        fileName: name,
        mimeTypesFilter: const [mime],
      ),
    );
    return saved != null;
  }
}
