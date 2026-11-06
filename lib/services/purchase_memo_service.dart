import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/purchase_models.dart';

/// Which document to generate for a purchase.
enum PurchaseDocType { memo, invoice }

extension PurchaseDocTypeX on PurchaseDocType {
  String get label => this == PurchaseDocType.memo ? 'Memo' : 'Invoice';
}

/// Builds a purchase memo / invoice PDF (retail or wholesale) and opens the
/// share sheet so it can be sent on WhatsApp (or any app). On web it
/// downloads the PDF instead.
class PurchaseMemoService {
  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
  static String _rs(double v) => 'Rs.${v.toStringAsFixed(2)}';

  static Future<void> share(PurchaseEntry e,
      {PurchaseDocType type = PurchaseDocType.memo}) async {
    final bytes = await _build(e, type);
    final kind = type == PurchaseDocType.invoice ? 'invoice' : 'memo';
    final ref = e.ref.isEmpty ? kind : e.ref;
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'purchase_${kind}_$ref.pdf',
    );
  }

  static Future<Uint8List> _build(PurchaseEntry e, PurchaseDocType type) async {
    final isInvoice = type == PurchaseDocType.invoice;
    final doc = pw.Document();
    final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
    final totalKg =
        e.totalKg > 0 ? e.totalKg : e.lines.fold<double>(0, (t, l) => t + l.kg);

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
              '${e.isWholesale ? 'WHOLESALE ' : ''}'
              '${isInvoice ? 'PURCHASE INVOICE' : 'PURCHASE MEMO'}',
              style: isInvoice ? bold : null,
            ),
          ),
          pw.Divider(),
          kv(e.isWholesale ? 'Vendor' : 'Supplier', e.party),
          kv(e.isWholesale ? 'Bill No' : 'Invoice No', e.ref),
          kv('Date', e.date),
          if (e.isWholesale) ...[
            if (e.farm.isNotEmpty) kv('Farm', e.farm),
            if (e.supervisor.isNotEmpty) kv('Supervisor', e.supervisor),
            if (e.vehicleNo.isNotEmpty) kv('Vehicle', e.vehicleNo),
            if (e.driverName.isNotEmpty) kv('Driver', e.driverName),
            if (e.branchName.isNotEmpty) kv('Branch', e.branchName),
          ],
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: [
              if (isInvoice) 'S.No',
              'Item', 'Birds', 'Kg', 'Rate', 'Disc.', 'Amount'
            ],
            data: [
              for (final MapEntry<int, PurchaseLine> x in e.lines.asMap().entries)
                [
                  if (isInvoice) '${x.key + 1}',
                  x.value.size.isEmpty
                      ? x.value.itemName
                      : '${x.value.itemName} (${x.value.size})',
                  _n(x.value.birds),
                  _n(x.value.kg),
                  _n(x.value.rate),
                  x.value.discount > 0 ? _n(x.value.discount) : '-',
                  _n(x.value.amount),
                ],
            ],
            headerStyle: bold,
            cellAlignment: pw.Alignment.centerRight,
            cellAlignments: {isInvoice ? 1 : 0: pw.Alignment.centerLeft},
            headerDecoration:
                const pw.BoxDecoration(color: PdfColors.grey300),
          ),
          pw.SizedBox(height: 10),
          if (e.isWholesale) ...[
            if (e.wagesPerKg > 0)
              kv('Wages',
                  e.wagesBasis == 'kg' ? '${_rs(e.wagesPerKg)} / kg' : _rs(e.wagesPerKg)),
            if (e.expensesPerKg > 0)
              kv('Expenses',
                  e.expensesBasis == 'kg' ? '${_rs(e.expensesPerKg)} / kg' : _rs(e.expensesPerKg)),
            if (e.tcsAmount > 0) kv('TCS', _rs(e.tcsAmount)),
            if (e.transportAmount > 0) kv('Transport', _rs(e.transportAmount)),
            for (final x in e.expenses)
              if (x.amount > 0)
                kv(x.expense.isEmpty ? 'Expense' : x.expense, _rs(x.amount)),
          ],
          pw.Divider(),
          kv('Total weight', '${_n(totalKg)} kg'),
          kv('Total amount', _rs(e.amount), b: true),
          kv('Paid', _rs(e.paid)),
          kv(isInvoice ? 'Balance due' : 'Balance', _rs(e.balance), b: true),
          if (isInvoice)
            kv('Payment status',
                e.balance <= 0.009 ? 'PAID' : (e.paid > 0 ? 'PARTLY PAID' : 'UNPAID')),
          if (e.notes.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text('Notes: ${e.notes}'),
          ],
          pw.SizedBox(height: 16),
          if (isInvoice) ...[
            pw.SizedBox(height: 28),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Receiver signature'),
                pw.Text('Authorised signature'),
              ],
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