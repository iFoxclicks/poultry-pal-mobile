import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import 'data_services.dart' show WholesaleSaleSummary;

class InvoiceService {
  /// Builds a simple thermal-style invoice PDF for a retail sale and opens
  /// the device share sheet so the user can pick WhatsApp (or any other
  /// app) to send it to the customer.
  static Future<void> shareRetailInvoice(RetailSale sale, {Rect? shareOrigin}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        // FIX: Removed marginAll from PdfPageFormat
        pageFormat: PdfPageFormat(80 * PdfPageFormat.mm, double.infinity),
        // FIX: Set margin on the Page widget instead
        margin: const pw.EdgeInsets.all(8 * PdfPageFormat.mm),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  'JEGADEESH POULTRY',
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Divider(),
              pw.Text('Bill No: ${sale.billNo}'),
              pw.Text('Date: ${sale.date}'),
              pw.Text('Customer: ${sale.customer}'),
              if (sale.phone != null && sale.phone!.isNotEmpty)
                pw.Text('Phone: ${sale.phone}'),
              pw.Divider(),
              ...sale.items.map(
                (item) => pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 2),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                            '${item.name} x${item.qty.toStringAsFixed(1)}'),
                      ),
                      pw.Text('Rs.${item.total.toStringAsFixed(2)}'),
                    ],
                  ),
                ),
              ),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('TOTAL',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                  pw.Text('Rs.${sale.amount.toStringAsFixed(2)}',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Center(child: pw.Text('Thank you, visit again!')),
            ],
          );
        },
      ),
    );

    if (kIsWeb) {
      // On web, we can't use file system - share the bytes directly
      final bytes = await pdf.save();
      // For web, we'll use a different approach - could use download or base64
      // For now, just show a message that web sharing is limited
      // In a real implementation, you might use a web-specific sharing library
      throw Exception('PDF sharing is not fully supported on web yet');
    } else {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/invoice_${sale.billNo}.pdf');
      await file.writeAsBytes(await pdf.save());

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Invoice ${sale.billNo} - Rs.${sale.amount.toStringAsFixed(2)} - jegadeesh Poultry',
        sharePositionOrigin: shareOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
      );
    }
  }

  /// Builds a wholesale invoice PDF and opens the share sheet.
  /// This uses the summary data available in WholesaleSaleSummary.
  static Future<void> shareWholesaleInvoice(WholesaleSaleSummary sale, {Rect? shareOrigin}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5, // A5 is a good size for wholesale invoices
        // FIX: Set margin on the Page widget instead of marginAll
        margin: const pw.EdgeInsets.all(10 * PdfPageFormat.mm),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  'JEGADEESH POULTRY - WHOLESALE',
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Divider(),
              pw.SizedBox(height: 6),
              
              // Header Info
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Invoice No: ${sale.invoice}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Text('Party: ${sale.party}', style: const pw.TextStyle(fontSize: 12)),
              pw.SizedBox(height: 16),

              // Amount Details
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Total Amount:'),
                        pw.Text('Rs.${sale.amount.toStringAsFixed(2)}', 
                            style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    if (sale.outstanding > 0) ...[
                      pw.SizedBox(height: 6),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Outstanding Due:', style: const pw.TextStyle(color: PdfColors.red)),
                          pw.Text('Rs.${sale.outstanding.toStringAsFixed(2)}', 
                              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.red)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              pw.SizedBox(height: 20),
              pw.Center(child: pw.Text('Thank you for your business!')),
            ],
          );
        },
      ),
    );

    if (kIsWeb) {
      // On web, we can't use file system - share the bytes directly
      final bytes = await pdf.save();
      // For web, we'll use a different approach - could use download or base64
      // For now, just show a message that web sharing is limited
      // In a real implementation, you might use a web-specific sharing library
      throw Exception('PDF sharing is not fully supported on web yet');
    } else {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/wholesale_invoice_${sale.invoice}.pdf');
      await file.writeAsBytes(await pdf.save());

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Wholesale Invoice ${sale.invoice} - Rs.${sale.amount.toStringAsFixed(2)} - jegadeesh Poultry',
        sharePositionOrigin: shareOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
      );
    }
  }
}