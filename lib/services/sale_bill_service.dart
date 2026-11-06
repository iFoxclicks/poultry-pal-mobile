import 'dart:typed_data';
import 'dart:ui' show Rect;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/driver_sale_models.dart';
import '../utils/parsing.dart';

// ──────────────────────────────────────────────────────────────────
// Delivery bill (DC) in the same layout as the printed "Jegadeesh
// Chicken" bill book: Box | Load Wt. lines on the left, totals on
// the right. Made on the phone and shared to WhatsApp as a picture
// (or PDF) so no paper is needed.
// ──────────────────────────────────────────────────────────────────

class SaleBillItem {
  final String itemName;
  final String size;
  final List<SaleWeigh> lines; // one per weighing line (boxes + kg)
  final double totalWeight; // all lines together (load weight)
  final double boxes;
  final double emptyWeight;
  final double netWeight; // birds weight
  final double birds;

  const SaleBillItem({
    required this.itemName,
    this.size = '',
    this.lines = const [],
    this.totalWeight = 0,
    this.boxes = 0,
    this.emptyWeight = 0,
    this.netWeight = 0,
    this.birds = 0,
  });
}

class SaleBillData {
  final String dcNo;
  final String date;
  final String customer;
  final String vehicle;
  final String driver;
  final String startTime; // "HH:mm"
  final String closeTime; // "HH:mm"
  final double cashPaid;
  final List<SaleBillItem> items;

  const SaleBillData({
    this.dcNo = '',
    this.date = '',
    required this.customer,
    this.vehicle = '',
    this.driver = '',
    this.startTime = '',
    this.closeTime = '',
    this.cashPaid = 0,
    this.items = const [],
  });

  factory SaleBillData.fromDraft(DriverSaleDraft d) => SaleBillData(
        dcNo: d.dcNo.isNotEmpty ? d.dcNo : d.displayBillNo,
        date: d.date,
        customer: d.customerName,
        vehicle: d.vehicleNo,
        driver: d.driverName,
        startTime: d.startTime,
        closeTime: d.closeTime,
        cashPaid: d.advanceAmount,
        items: [
          for (final it in d.items)
            SaleBillItem(
              itemName: it.itemName,
              size: it.size,
              lines: it.weighs,
              totalWeight: it.loadWeight,
              boxes: it.noOfTare,
              emptyWeight: it.emptyWeight,
              netWeight: it.kg,
              birds: it.birds,
            ),
        ],
      );
}

class SaleBillService {
  static final _navy = PdfColor.fromInt(0xFF1F3A6E);
  static final _ink = PdfColor.fromInt(0xFF1B2A9E); // "blue pen" for filled-in values
  static final _red = PdfColor.fromInt(0xFFC8102E);

  // ── formatting ────────────────────────────────────────────────
  static String _t(double v) {
    if (v == 0) return '';
    final s = v.toStringAsFixed(2);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static String _date(String raw) {
    final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
    if (d == null) return raw;
    return '${d.day}/${d.month}/${(d.year % 100).toString().padLeft(2, '0')}';
  }

  static String _clock12(String hhmm) {
    final p = hhmm.split(':');
    if (p.length != 2) return '';
    final h = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    if (h == null || m == null) return '';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${m.toString().padLeft(2, '0')} ${h >= 12 ? 'PM' : 'AM'}';
  }

  // ── PDF ───────────────────────────────────────────────────────
  static Future<Uint8List> pdf(SaleBillData d) async {
    pw.ThemeData theme = pw.ThemeData();
    try {
      // Tamil customer names need a Tamil font (downloaded once; skipped when offline).
      final fonts = await Future.wait([
        PdfGoogleFonts.notoSansRegular(),
        PdfGoogleFonts.notoSansBold(),
        PdfGoogleFonts.notoSansTamilRegular(),
      ]).timeout(const Duration(seconds: 6));
      theme = pw.ThemeData.withFont(
        base: fonts[0],
        bold: fonts[1],
        fontFallback: [fonts[2]],
      );
    } catch (_) {}
    final doc = pw.Document(theme: theme);
    final items = d.items.isEmpty ? [const SaleBillItem(itemName: '')] : d.items;
    for (final it in items) {
      doc.addPage(_page(d, it));
    }
    return doc.save();
  }

  static pw.Page _page(SaleBillData d, SaleBillItem it) {
    var lines = it.lines.where((l) => l.kg > 0 || l.boxes > 0).toList();
    final total =
        it.totalWeight > 0 ? it.totalWeight : lines.fold(0.0, (s, l) => s + l.kg);
    final boxes = it.boxes > 0 ? it.boxes : lines.fold(0.0, (s, l) => s + l.boxes);
    if (lines.isEmpty && (total > 0 || boxes > 0)) {
      lines = [SaleWeigh(boxes: boxes, kg: total)];
    }
    final empty = it.emptyWeight;
    final net = it.netWeight > 0 ? it.netWeight : (total - empty > 0 ? total - empty : 0.0);
    final avg = it.birds > 0 && net > 0 ? net / it.birds : 0.0;

    final half = (lines.length + 1) ~/ 2;
    final perSide = half < 10 ? 10 : half;
    final rowH = (270.0 / (perSide + 1)).clamp(10.0, 17.0).toDouble();
    final valSize = (rowH - 5).clamp(7.0, 11.0).toDouble();

    pw.Widget cell(String text, {bool head = false}) => pw.Container(
          height: rowH,
          alignment: pw.Alignment.center,
          child: pw.Text(
            text,
            style: pw.TextStyle(
              fontSize: head ? 8 : valSize,
              fontWeight: head ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: head ? _navy : _ink,
            ),
          ),
        );

    final table = pw.Table(
      border: pw.TableBorder.all(color: _navy, width: 0.6),
      columnWidths: {
        0: const pw.FlexColumnWidth(1),
        1: const pw.FlexColumnWidth(2),
        2: const pw.FlexColumnWidth(2),
        3: const pw.FlexColumnWidth(1),
        4: const pw.FlexColumnWidth(2),
        5: const pw.FlexColumnWidth(2),
      },
      children: [
        pw.TableRow(children: [
          cell('Box', head: true),
          cell('Load Wt.', head: true),
          cell('Empty Wt.', head: true),
          cell('Box', head: true),
          cell('Load Wt.', head: true),
          cell('Empty Wt.', head: true),
        ]),
        for (var i = 0; i < perSide; i++)
          pw.TableRow(children: [
            cell(i < lines.length ? _t(lines[i].boxes) : ''),
            cell(i < lines.length ? _t(lines[i].kg) : ''),
            cell(''),
            cell(i + perSide < lines.length ? _t(lines[i + perSide].boxes) : ''),
            cell(i + perSide < lines.length ? _t(lines[i + perSide].kg) : ''),
            cell(''),
          ]),
      ],
    );

    final logo = pw.Container(
      width: 36,
      height: 36,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        shape: pw.BoxShape.circle,
        border: pw.Border.all(color: _red, width: 1.6),
      ),
      child: pw.Text('JCS',
          style: pw.TextStyle(
              color: _red, fontWeight: pw.FontWeight.bold, fontSize: 10)),
    );

    final header = pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: pw.Row(children: [
        logo,
        pw.SizedBox(width: 8),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.RichText(
            text: pw.TextSpan(children: [
              pw.TextSpan(
                  text: 'Jegadeesh ',
                  style: pw.TextStyle(
                      color: _red,
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                      fontStyle: pw.FontStyle.italic)),
              pw.TextSpan(
                  text: 'Chicken',
                  style: pw.TextStyle(
                      color: _red,
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      fontStyle: pw.FontStyle.italic)),
            ]),
          ),
          pw.Text('S.P.S. Colony, Near Cine Park Theatre,',
              style: pw.TextStyle(fontSize: 7, color: _navy)),
          pw.Text('Rakkiyapalayam Road, Tirupur-641 604',
              style: pw.TextStyle(fontSize: 7, color: _navy)),
          pw.Text('Mobile: 99656 57132, 87603 94041',
              style: pw.TextStyle(fontSize: 7, color: _navy)),
        ]),
      ]),
    );

    final itemLine = [
      if (it.itemName.isNotEmpty) it.itemName,
      if (it.size.isNotEmpty) it.size,
    ].join('  ·  ');

    final toRow = pw.Container(
      height: 38,
      decoration: pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: _navy, width: 0.8),
          bottom: pw.BorderSide(color: _navy, width: 0.8),
        ),
      ),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(4),
            child: pw.Text('Supervisor Name:',
                style: pw.TextStyle(
                    fontSize: 8, fontWeight: pw.FontWeight.bold, color: _navy)),
          ),
        ),
        pw.Container(width: 0.8, color: _navy),
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(4),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Row(children: [
                pw.Text('To : ',
                    style: pw.TextStyle(
                        fontSize: 8, fontWeight: pw.FontWeight.bold, color: _navy)),
                pw.Expanded(
                  child: pw.Text(d.customer,
                      maxLines: 1,
                      style: pw.TextStyle(
                          fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
                ),
              ]),
              if (itemLine.isNotEmpty)
                pw.Text(itemLine, style: pw.TextStyle(fontSize: 9, color: _ink)),
            ]),
          ),
        ),
      ]),
    );

    final bottom = pw.Container(
      height: 20,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8),
      decoration: pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _navy, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text('Received by',
              style: pw.TextStyle(
                  fontSize: 8, fontWeight: pw.FontWeight.bold, color: _navy)),
          pw.Text('Supervisor Sign',
              style: pw.TextStyle(
                  fontSize: 8, fontWeight: pw.FontWeight.bold, color: _navy)),
        ],
      ),
    );

    pw.Widget field(String k, String v) => pw.Expanded(
          child: pw.Container(
            alignment: pw.Alignment.centerLeft,
            padding: const pw.EdgeInsets.symmetric(horizontal: 5),
            decoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 0.4)),
            ),
            child: pw.Row(children: [
              pw.SizedBox(
                width: 66,
                child: pw.Text(k,
                    style: pw.TextStyle(
                        fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: _navy)),
              ),
              pw.Text(': ', style: pw.TextStyle(fontSize: 8, color: _navy)),
              pw.Expanded(
                child: pw.Text(v,
                    maxLines: 1,
                    style: pw.TextStyle(
                        fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
              ),
            ]),
          ),
        );

    final right = pw.Container(
      width: 165,
      decoration: pw.BoxDecoration(
        border: pw.Border(left: pw.BorderSide(color: _navy, width: 0.8)),
      ),
      child: pw.Column(children: [
        field('D.C. No.', d.dcNo),
        field('Date', _date(d.date)),
        field('Total weight', _t(total)),
        field('Empty', _t(empty)),
        field('Birds weight', _t(net)),
        field('No. Of birds', _t(it.birds)),
        field('Avg. Weight', avg > 0 ? avg.toStringAsFixed(3) : ''),
        field('Starting time', _clock12(d.startTime)),
        field('Closing time', _clock12(d.closeTime)),
        field('Vehicle no.', d.vehicle),
        field('Driver name', d.driver),
        field('Cash paid', d.cashPaid > 0 ? 'Rs. ${_t(d.cashPaid)}' : ''),
        field('Rate', ''),
      ]),
    );

    final pageH = PdfPageFormat.a5.landscape.height - 28;
    return pw.Page(
      pageFormat: PdfPageFormat.a5.landscape,
      margin: const pw.EdgeInsets.all(14),
      build: (_) => pw.Container(
        height: pageH,
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _navy, width: 1.2)),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                header,
                toRow,
                table,
                pw.Spacer(),
                bottom,
              ],
            ),
          ),
          right,
        ]),
      ),
    );
  }

  // ── picture (what gets sent on WhatsApp) ──────────────────────
  static Future<List<Uint8List>> images(Uint8List pdfBytes) async {
    final out = <Uint8List>[];
    await for (final page in Printing.raster(pdfBytes, dpi: 170)) {
      out.add(await page.toPng());
    }
    return out;
  }

  static String _name(SaleBillData d) {
    final no = d.dcNo.isEmpty ? 'bill' : d.dcNo.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return 'DC_$no';
  }

  static String _caption(SaleBillData d) {
    final kg = d.items.fold(0.0, (s, i) => s + i.netWeight);
    final birds = d.items.fold(0.0, (s, i) => s + i.birds);
    return 'Jegadeesh Chicken - D.C. ${d.dcNo} - ${_date(d.date)}\n'
        '${d.customer}: ${_t(kg)} kg, ${_t(birds)} birds';
  }

  /// Opens the share sheet with the bill as picture(s): pick WhatsApp -> customer.
  static Future<void> shareImages(SaleBillData d, List<Uint8List> pngs) async {
    final base = _name(d);
    final names = [
      for (var i = 0; i < pngs.length; i++)
        pngs.length == 1 ? '$base.png' : '${base}_${i + 1}.png',
    ];
    await Share.shareXFiles(
      [
        for (var i = 0; i < pngs.length; i++)
          XFile.fromData(pngs[i], mimeType: 'image/png', name: names[i]),
      ],
      fileNameOverrides: names,
      text: _caption(d),
      sharePositionOrigin: const Rect.fromLTWH(0, 0, 1, 1),
    );
  }

  static Future<void> sharePdf(SaleBillData d, Uint8List bytes) =>
      Printing.sharePdf(bytes: bytes, filename: '${_name(d)}.pdf');
}
