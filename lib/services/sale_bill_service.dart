import 'dart:typed_data';
import 'dart:ui' show Rect;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../models/driver_sale_models.dart';
import '../models/wholesale_models.dart';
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
  final double rate; // wholesale bills only
  final double amount; // wholesale bills only

  const SaleBillItem({
    required this.itemName,
    this.size = '',
    this.lines = const [],
    this.totalWeight = 0,
    this.boxes = 0,
    this.emptyWeight = 0,
    this.netWeight = 0,
    this.birds = 0,
    this.rate = 0,
    this.amount = 0,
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
  // Wholesale accountant memo / invoice (same layout, extra fields)
  final bool wholesale;
  final bool invoice;
  final double totalAmount;
  final double balance;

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
    this.wholesale = false,
    this.invoice = false,
    this.totalAmount = 0,
    this.balance = 0,
  });

  /// Wholesale accountant sale -> the same delivery bill. Memo = bill as is,
  /// Invoice = bill + Amount / Paid / Balance and amount in words.
  factory SaleBillData.fromWholesale(WholesaleEntry e, {bool invoice = false}) {
    final lines = e.typeLines
        .where((t) => t.netWeight > 0 || t.amount > 0 || t.birds > 0)
        .toList();
    final boxesTotal = asDouble(e.raw['totalNoOfTare']);
    final items = lines.isNotEmpty
        ? [
            for (var i = 0; i < lines.length; i++)
              SaleBillItem(
                itemName: lines[i].name.isEmpty ? 'Birds' : lines[i].name,
                size: lines[i].size,
                totalWeight: lines[i].loadWeight,
                boxes: lines[i].noOfTare > 0 ? lines[i].noOfTare : (i == 0 ? boxesTotal : 0),
                emptyWeight: lines[i].emptyWeight,
                netWeight: lines[i].netWeight,
                birds: lines[i].birds,
                rate: lines[i].rate,
                amount: lines[i].amount > 0
                    ? lines[i].amount
                    : lines[i].netWeight * lines[i].rate,
              ),
          ]
        : [
            SaleBillItem(
              itemName: 'Birds',
              totalWeight: e.loadWeight,
              boxes: boxesTotal,
              emptyWeight: e.emptyWeight,
              netWeight: e.kg,
              birds: e.birds,
              rate: e.rate,
              amount: e.amount,
            ),
          ];
    return SaleBillData(
      dcNo: e.dcNo.isNotEmpty ? e.dcNo : e.invoice,
      date: e.date,
      customer: e.party,
      vehicle: asString(e.raw['vehicleNo']),
      driver: asString(e.raw['driverName']),
      startTime: asString(e.raw['startTime']),
      closeTime: asString(e.raw['closeTime']),
      cashPaid: e.paid,
      wholesale: true,
      invoice: invoice,
      totalAmount: e.amount,
      balance: e.outstanding,
      items: items,
    );
  }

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

  static String _money(double v) {
    final s = v.toStringAsFixed(2);
    final parts = s.split('.');
    var n = parts[0];
    if (n.length > 3) {
      final head = n.substring(0, n.length - 3);
      final tail = n.substring(n.length - 3);
      n = head.replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},') + ',' + tail;
    }
    return '$n.${parts[1]}';
  }

  static const _ones = [
    '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten',
    'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen',
    'Eighteen', 'Nineteen',
  ];
  static const _tens = [
    '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety',
  ];

  static String _below1000(int n) {
    final out = <String>[];
    if (n >= 100) {
      out.add('${_ones[n ~/ 100]} Hundred');
      n %= 100;
    }
    if (n >= 20) {
      out.add(_tens[n ~/ 10] + (n % 10 > 0 ? ' ${_ones[n % 10]}' : ''));
    } else if (n > 0) {
      out.add(_ones[n]);
    }
    return out.join(' ');
  }

  /// Indian-system amount in words, e.g. "Rupees One Lakh Twenty Thousand Only".
  static String _words(double amount) {
    final a = amount.abs();
    final rupees = a.floor();
    final paise = ((a - rupees) * 100).round();
    if (rupees == 0 && paise == 0) return 'Rupees Zero Only';
    final parts = <String>[];
    final crore = rupees ~/ 10000000;
    final lakh = (rupees % 10000000) ~/ 100000;
    final thousand = (rupees % 100000) ~/ 1000;
    final rest = rupees % 1000;
    if (crore > 0) parts.add('${_below1000(crore)} Crore');
    if (lakh > 0) parts.add('${_below1000(lakh)} Lakh');
    if (thousand > 0) parts.add('${_below1000(thousand)} Thousand');
    if (rest > 0) parts.add(_below1000(rest));
    var w = 'Rupees ${parts.isEmpty ? 'Zero' : parts.join(' ')}';
    if (paise > 0) w += ' and ${_below1000(paise)} Paise';
    return '$w Only';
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
    for (var i = 0; i < items.length; i++) {
      doc.addPage(_page(d, items[i], last: i == items.length - 1, multi: items.length > 1));
    }
    return doc.save();
  }

  static pw.Page _page(SaleBillData d, SaleBillItem it,
      {bool last = true, bool multi = false}) {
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
            cell(i == 0 && d.wholesale ? _t(empty) : ''),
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

    final words = (d.wholesale && d.invoice)
        ? pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: _navy, width: 0.8)),
            ),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('AMOUNT IN WORDS',
                  style: pw.TextStyle(
                      fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: _navy)),
              pw.Text(_words(d.totalAmount),
                  maxLines: 1, style: pw.TextStyle(fontSize: 8, color: _ink)),
            ]),
          )
        : null;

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

    final fields = <pw.Widget>[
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
    ];
    if (d.wholesale && d.invoice) {
      fields.add(field('Rate', _t(it.rate)));
      fields.add(field('Amount', it.amount > 0 ? 'Rs. ${_money(it.amount)}' : ''));
      if (last) {
        if (multi) fields.add(field('Bill total', 'Rs. ${_money(d.totalAmount)}'));
        fields.add(field('Paid', d.cashPaid > 0 ? 'Rs. ${_money(d.cashPaid)}' : ''));
        fields.add(field('Balance due', 'Rs. ${_money(d.balance)}'));
      }
    } else {
      final showCash = d.cashPaid > 0 && (!d.wholesale || last);
      fields.add(field('Cash paid', showCash ? 'Rs. ${_t(d.cashPaid)}' : ''));
      fields.add(field('Rate', _t(it.rate)));
    }

    final right = pw.Container(
      width: 165,
      decoration: pw.BoxDecoration(
        border: pw.Border(left: pw.BorderSide(color: _navy, width: 0.8)),
      ),
      child: pw.Column(children: fields),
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
                if (words != null) words,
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