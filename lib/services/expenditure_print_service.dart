import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/models.dart';
import '../utils/parsing.dart';

/// Landscape A4 print of the Expenditure list (web "Print" button).
class ExpenditurePrintService {
  static String _day(String raw) {
    final d = parseAppDate(raw);
    return d == null ? raw : DateFormat('dd-MM-yyyy').format(d);
  }

  static Future<void> printReport(
    List<Expenditure> list, {
    required String filterSummary,
    required String Function(Expenditure) accountNameOf,
  }) async {
    // Unicode fonts (₹, Tamil) are fetched once; offline we fall back to the
    // built-in font, which only has Latin characters.
    pw.ThemeData? theme;
    try {
      theme = pw.ThemeData.withFont(
        base: await PdfGoogleFonts.notoSansRegular(),
        bold: await PdfGoogleFonts.notoSansBold(),
        fontFallback: [await PdfGoogleFonts.notoSansTamilRegular()],
      );
    } catch (_) {
      theme = null;
    }
    final unicode = theme != null;
    String t(String s) => unicode
        ? s
        : s
            .replaceAll('₹', 'Rs.')
            .replaceAll('—', '-')
            .replaceAll('•', '|')
            .replaceAll(RegExp(r'[^\x00-\xFF]'), '?');
    final money =
        NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
    final total = list.fold<double>(0, (s, e) => s + e.amount);

    final doc = pw.Document(theme: theme);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      maxPages: 500,
      build: (_) => [
        pw.Text('Expenditure Report',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text(
          t('$filterSummary  •  ${list.length} entr${list.length == 1 ? 'y' : 'ies'}'
              '  •  Printed: ${DateFormat('dd-MM-yyyy').format(DateTime.now())}'),
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: [
            'Date',
            'Head',
            'Vendor',
            'Bill No',
            'Amount',
            'Mode',
            'Account',
            'Type',
            'Notes',
          ],
          data: [
            for (final e in list)
              [
                _day(e.dayKey),
                e.head,
                e.vendor.isEmpty ? '—' : e.vendor,
                e.billNo.isEmpty ? '—' : e.billNo,
                money.format(e.amount),
                e.mode,
                accountNameOf(e).isEmpty ? '—' : accountNameOf(e),
                e.isWholesale ? 'Wholesale' : 'Retail',
                e.notes.isEmpty ? '—' : e.notes,
              ].map(t).toList(),
          ],
          headerStyle:
              pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          cellStyle: const pw.TextStyle(fontSize: 8),
          cellAlignments: {4: pw.Alignment.centerRight},
        ),
        pw.SizedBox(height: 8),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(t('TOTAL  ${money.format(total)}'),
              style:
                  pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        ),
      ],
    ));

    await Printing.layoutPdf(
      name: 'expenditure-report',
      format: PdfPageFormat.a4.landscape,
      onLayout: (_) => doc.save(),
    );
  }
}
