import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/wholesale_models.dart';

enum WsDocType { memo, invoice }

/// Builds a wholesale memo / invoice PDF and opens the share sheet
/// (WhatsApp or any app; downloads on web).
class WholesaleDocService {
  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  static String _rs(double v) => 'Rs.${v.toStringAsFixed(2)}';

  static Future<void> share(WholesaleEntry e, {WsDocType type = WsDocType.memo}) async {
    final bytes = await _build(e, type);
    final kind = type == WsDocType.invoice ? 'invoice' : 'memo';
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'wholesale_${kind}_${e.invoice.isEmpty ? e.id : e.invoice}.pdf',
    );
  }

  static Future<Uint8List> _build(WholesaleEntry e, WsDocType type) async {
    final isInvoice = type == WsDocType.invoice;
    final doc = pw.Document();
    final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);

    pw.Widget kv(String k, String v, {bool b = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(k, style: b ? bold : null),
              pw.Text(v, style: b ? bold : null),
            ],
          ),
        );

    final List<List<String>> rows;
    final List<String> headers;
    if (e.typeLines.isNotEmpty) {
      headers = [if (isInvoice) 'S.No', 'Type', 'Birds', 'Kg', 'Rate', 'Amount'];
      rows = [
        for (var i = 0; i < e.typeLines.length; i++)
          [
            if (isInvoice) '${i + 1}',
            e.typeLines[i].label,
            _n(e.typeLines[i].birds),
            _n(e.typeLines[i].netWeight),
            _n(e.typeLines[i].rate),
            _n(e.typeLines[i].amount),
          ],
      ];
    } else if (e.groupItems.isNotEmpty) {
      headers = [if (isInvoice) 'S.No', 'Item', 'Qty', 'Rate'];
      rows = [
        for (var i = 0; i < e.groupItems.length; i++)
          [
            if (isInvoice) '${i + 1}',
            e.groupItems[i].itemName,
            _n(e.groupItems[i].qty),
            e.groupItems[i].rate > 0 ? _n(e.groupItems[i].rate) : '-',
          ],
      ];
    } else {
      headers = [if (isInvoice) 'S.No', 'Birds', 'Kg', 'Rate'];
      rows = [
        [if (isInvoice) '1', _n(e.birds), _n(e.kg), _n(e.rate)],
      ];
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Center(
            child: pw.Text('JAGADEESH POULTRY',
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          ),
          pw.Center(
            child: pw.Text(
              'WHOLESALE ${isInvoice ? 'INVOICE' : 'MEMO'}',
              style: isInvoice ? bold : null,
            ),
          ),
          pw.Divider(),
          kv('Customer', e.party),
          kv('Invoice No', e.invoice),
          if (e.billNo.isNotEmpty) kv('Bill No', e.billNo),
          if (e.dcNo.isNotEmpty) kv('DC No', e.dcNo),
          kv('Date', e.date),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: bold,
            cellAlignment: pw.Alignment.centerRight,
            cellAlignments: {isInvoice ? 1 : 0: pw.Alignment.centerLeft},
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          ),
          pw.SizedBox(height: 10),
          pw.Divider(),
          kv('Total weight', '${_n(e.kg)} kg'),
          kv('Total amount', _rs(e.amount), b: true),
          kv('Paid', _rs(e.paid)),
          kv(isInvoice ? 'Balance due' : 'Balance', _rs(e.outstanding), b: true),
          if (isInvoice)
            kv('Payment status',
                e.outstanding <= 0.009 ? 'PAID' : (e.paid > 0 ? 'PARTLY PAID' : 'UNPAID')),
          if (e.remarks.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text('Remarks: ${e.remarks}'),
          ],
          pw.SizedBox(height: 16),
          if (isInvoice) ...[
            pw.SizedBox(height: 28),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [pw.Text('Receiver signature'), pw.Text('Authorised signature')],
            ),
            pw.SizedBox(height: 12),
          ],
          pw.Center(child: pw.Text('Thank you')),
        ],
      ),
    );
    return doc.save();
  }
}
