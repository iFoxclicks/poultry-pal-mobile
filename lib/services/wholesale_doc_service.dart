import 'package:printing/printing.dart';
import '../models/wholesale_models.dart';
import 'sale_bill_service.dart';

enum WsDocType { memo, invoice }

/// Wholesale memo / invoice. Both use the same delivery-bill layout as the
/// driver's bill (Jegadeesh Chicken D.C.): the memo is the bill itself, the
/// invoice adds Amount / Paid / Balance and the amount in words.
/// Opens the share sheet (WhatsApp or any app; downloads on web).
class WholesaleDocService {
  static Future<void> share(WholesaleEntry e, {WsDocType type = WsDocType.memo}) async {
    final isInvoice = type == WsDocType.invoice;
    final data = SaleBillData.fromWholesale(e, invoice: isInvoice);
    final bytes = await SaleBillService.pdf(data);
    final kind = isInvoice ? 'invoice' : 'memo';
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'wholesale_${kind}_${e.invoice.isEmpty ? e.id : e.invoice}.pdf',
    );
  }
}