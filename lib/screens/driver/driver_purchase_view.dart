import 'package:flutter/material.dart';
import '../../models/driver_purchase_models.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';

// ── small shared helpers (also used by the purchase form) ─────────────
/// "23:10" -> TimeOfDay
TimeOfDay? parseClock(String s) {
  final p = s.split(':');
  if (p.length != 2) return null;
  final h = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  if (h == null || m == null) return null;
  return TimeOfDay(hour: h, minute: m);
}

/// TimeOfDay -> "23:10" (what we send to / read from the server)
String clockToStr(TimeOfDay? t) => t == null
    ? ''
    : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "23:10" -> "11:10 PM"
String clock12(String s) {
  final t = parseClock(s);
  if (t == null) return '—';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour >= 12 ? 'PM' : 'AM'}';
}

String _q(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _date(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

// ── view page ────────────────────────────────────────────────────────
class DriverPurchaseViewPage extends StatelessWidget {
  final DriverDraft draft;
  const DriverPurchaseViewPage({super.key, required this.draft});

  static const _head = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700);
  static const _cell = TextStyle(fontSize: 14);
  static const _bold = TextStyle(fontSize: 14, fontWeight: FontWeight.w800);

  Widget _section(String title, Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: AppShadow.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      );

  Widget _t(String s, {TextStyle style = _cell, TextAlign align = TextAlign.left}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Text(s, style: style, textAlign: align),
      );

  TableBorder get _border =>
      TableBorder.all(color: AppColors.border, borderRadius: BorderRadius.circular(8));

  /// 2-column "label | value" table (like the printed slip's header / totals).
  Widget _kv(List<(String, String)> rows) => Table(
        border: _border,
        columnWidths: const {0: FlexColumnWidth(5), 1: FlexColumnWidth(6)},
        children: [
          for (final r in rows)
            TableRow(children: [
              Container(color: AppColors.bgPage, child: _t(r.$1, style: _head)),
              _t(r.$2.isEmpty ? '—' : r.$2, style: _bold),
            ]),
        ],
      );

  Widget _boxTable(DriverDraftItem it) {
    final sets = it.sets;
    return Table(
      border: _border,
      columnWidths: const {
        0: FixedColumnWidth(44),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
        3: FlexColumnWidth(),
      },
      children: [
        TableRow(
          decoration: const BoxDecoration(color: AppColors.bgPage),
          children: [
            _t('No.', style: _head),
            _t('Boxes', style: _head, align: TextAlign.center),
            _t('Birds / box', style: _head, align: TextAlign.center),
            _t('Birds', style: _head, align: TextAlign.right),
          ],
        ),
        if (sets.isEmpty)
          // older entries (or no set breakdown): only totals are known
          TableRow(children: [
            _t('1'),
            _t(_q(it.noOfTare), align: TextAlign.center),
            _t('—', align: TextAlign.center),
            _t(_q(it.birds), align: TextAlign.right),
          ])
        else
          for (var i = 0; i < sets.length; i++)
            TableRow(children: [
              _t('${i + 1}'),
              _t(_q(sets[i].boxes), align: TextAlign.center),
              _t(_q(sets[i].perBox), align: TextAlign.center),
              _t(_q(sets[i].birds), align: TextAlign.right),
            ]),
        TableRow(
          decoration: const BoxDecoration(color: AppColors.primaryLight),
          children: [
            _t('Total', style: _bold),
            _t(
                _q(sets.isEmpty
                    ? it.noOfTare
                    : sets.fold(0.0, (s, x) => s + x.boxes)),
                style: _bold,
                align: TextAlign.center),
            _t('', align: TextAlign.center),
            _t(_q(it.birds), style: _bold, align: TextAlign.right),
          ],
        ),
      ],
    );
  }

  Widget _weightTable(DriverDraftItem it) {
    final avg = it.birds > 0 && it.kg > 0 ? it.kg / it.birds : 0.0;
    return _kv([
      ('Total weight (kg)', it.loadWeight > 0 ? _q(it.loadWeight) : ''),
      ('Less empty weight (kg)', it.emptyWeight > 0 ? _q(it.emptyWeight) : ''),
      ('Net weight (kg)', _q(it.kg)),
      ('No. of birds', _q(it.birds)),
      ('Avg weight (kg)', avg > 0 ? avg.toStringAsFixed(3) : ''),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: Text(d.billNo.isEmpty ? 'Purchase bill' : 'Bill ${d.billNo}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // Big summary strip
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _big(_q(d.totalBirds), 'Birds'),
                _big('${_q(d.totalKg)} kg', 'Net weight'),
                _big(
                    d.totalBirds > 0 && d.totalKg > 0
                        ? (d.totalKg / d.totalBirds).toStringAsFixed(3)
                        : '—',
                    'Avg kg'),
              ],
            ),
          ),
          const SizedBox(height: 14),

          _section(
            'Bill details',
            _kv([
              ('Date', _date(d.date)),
              ('Bill no', d.billNo),
              ('Vendor', d.vendorName),
              ('Farm', d.farm),
              ('Supervisor', d.supervisor),
              ('Vehicle no.', d.vehicleNo),
              ('Driver', d.driverName),
              ('Farm in time', clock12(d.farmTimeIn)),
              ('Farm out time', clock12(d.farmTimeOut)),
              if (d.fromKm > 0 || d.toKm > 0)
                ('Km (from → to)', '${_q(d.fromKm)} → ${_q(d.toKm)}'),
            ]),
          ),

          for (var i = 0; i < d.items.length; i++) ...[
            _section(
              '${d.items[i].itemName}${d.items[i].size.isEmpty ? '' : ' · ${d.items[i].size}'}  —  Boxes',
              _boxTable(d.items[i]),
            ),
            _section('Weight', _weightTable(d.items[i])),
          ],

          if (d.expenses.isNotEmpty)
            _section(
              'Expenses',
              Table(
                border: _border,
                columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2)},
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: AppColors.bgPage),
                    children: [
                      _t('Expense', style: _head),
                      _t('Amount (₹)', style: _head, align: TextAlign.right),
                    ],
                  ),
                  for (final x in d.expenses)
                    TableRow(children: [
                      _t(x.head),
                      _t(_q(x.amount), align: TextAlign.right),
                    ]),
                  TableRow(
                    decoration: const BoxDecoration(color: AppColors.primaryLight),
                    children: [
                      _t('Total', style: _bold),
                      _t(_q(d.totalExpenses), style: _bold, align: TextAlign.right),
                    ],
                  ),
                ],
              ),
            ),

          if (d.paidToFarm > 0)
            _section('Cash paid to farm', _kv([('Amount (₹)', _q(d.paidToFarm))])),

          if (d.notes.isNotEmpty) _section('Notes', Text(d.notes)),

          if (d.isRejected && d.rejectReason.isNotEmpty)
            _section('Rejected', Text(d.rejectReason,
                style: const TextStyle(color: AppColors.red))),
        ],
      ),
    );
  }

  Widget _big(String value, String label) => Column(
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.primary)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      );
}
