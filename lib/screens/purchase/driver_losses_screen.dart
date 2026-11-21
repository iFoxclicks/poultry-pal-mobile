import 'package:flutter/material.dart';

import '../../models/driver_loss_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_loss_service.dart';
import '../../theme.dart';

// Colour limits (change here if your normal levels are different).
const _mortAmber = 0.5; // % of birds bought
const _mortRed = 1.0;
const _shrinkAmber = 3.0; // % of kg bought
const _shrinkRed = 5.0;

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _q(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
String _pct(double v) => '${v.toStringAsFixed(2)}%';
String _day(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

Color _tone(double v, double amber, double red) =>
    v >= red ? AppColors.red : (v >= amber ? AppColors.amber : AppColors.primary);
Color _toneBg(double v, double amber, double red) =>
    v >= red ? AppColors.redLight : (v >= amber ? AppColors.amberLight : AppColors.primaryLight);

/// Admin / wholesale accountant: dead birds (mortality) and weight lost (shrinkage).
/// Drivers never see this screen or these numbers.
class DriverLossesScreen extends StatefulWidget {
  const DriverLossesScreen({super.key});

  @override
  State<DriverLossesScreen> createState() => _DriverLossesScreenState();
}

class _DriverLossesScreenState extends State<DriverLossesScreen> {
  DateTimeRange _range = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 6)),
    end: DateTime.now(),
  );
  LossReport _r = const LossReport();
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DriverLossService.load(_iso(_range.start), _iso(_range.end));
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.message : 'Could not load the report');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      initialDateRange: _range,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (r != null) {
      _range = r;
      _load();
    }
  }

  void _quick(int days) {
    _range = DateTimeRange(
      start: DateTime.now().subtract(Duration(days: days - 1)),
      end: DateTime.now(),
    );
    _load();
  }

  void _help() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('How it is calculated'),
        content: const SingleChildScrollView(
          child: Text(
            'One cycle = what a driver bought on one night and sold the next morning.\n\n'
            'Mortality % = dead birds (at the farm + on the way + at the customer) ÷ birds bought × 100.\n\n'
            'Weight lost = kg bought − kg sold.\n\n'
            'Shrinkage % = weight lost by the live birds ÷ kg bought × 100. The estimated weight of the birds '
            'that died before delivery is taken out first, so mortality and shrinkage are not counted twice.\n\n'
            'Totals only count COMPLETE cycles (sales entered). Colours: green normal, orange watch, red high '
            '(mortality ${_mortAmber}% / ${_mortRed}%, shrinkage ${_shrinkAmber}% / ${_shrinkRed}%).\n\n'
            'Drivers only enter how many birds died. They cannot see any percentage.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
        ],
      ),
    );
  }

  // ── pieces ────────────────────────────────────────────────────
  Widget _metric(String title, String big, String small, Color fg, Color bg) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            Text(big,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: fg)),
            const SizedBox(height: 2),
            Text(small,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ]),
        ),
      );

  Widget _chip(String t, {Color? fg, Color? bg}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg ?? AppColors.bgPage,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(t,
            style: TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w600, color: fg ?? AppColors.textSecondary)),
      );

  Widget _kv(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(k, style: const TextStyle(fontSize: 13.5))),
          const SizedBox(width: 12),
          Text(v,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  color: color)),
        ]),
      );

  Widget _summary() {
    final t = _r.totals;
    if (t.completeCycles == 0) {
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            t.cycles == 0
                ? 'No purchases in these dates.'
                : 'No complete cycle yet. A cycle is complete when the morning sales of a night purchase are entered.',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${t.completeCycles} complete of ${t.cycles} cycles',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(children: [
            _metric(
              'Mortality (dead birds)',
              _pct(t.mortalityPct),
              '${_q(t.totalDead)} of ${_q(t.purchasedBirds)} birds',
              _tone(t.mortalityPct, _mortAmber, _mortRed),
              _toneBg(t.mortalityPct, _mortAmber, _mortRed),
            ),
            const SizedBox(width: 10),
            _metric(
              'Shrinkage (weight lost)',
              _pct(t.shrinkagePct),
              '${_q(t.liveLossKg)} kg of ${_q(t.purchasedKg)} kg',
              _tone(t.shrinkagePct, _shrinkAmber, _shrinkRed),
              _toneBg(t.shrinkagePct, _shrinkAmber, _shrinkRed),
            ),
          ]),
          const SizedBox(height: 12),
          _kv('Dead at the farm', _q(t.deadFarm)),
          _kv('Dead on the way', _q(t.deadTransit)),
          _kv('Dead at the customer', _q(t.deadCustomer)),
          const Divider(),
          _kv('Kg bought → kg sold', '${_q(t.purchasedKg)} → ${_q(t.soldKg)}'),
          _kv('Total weight difference', '${_q(t.lossKg)} kg (${_pct(t.lossPct)})'),
          _kv('  of which dead birds (est.)', '${_q(t.deadEstKg)} kg'),
        ]),
      ),
    );
  }

  Widget _groupCard(String title, String note, List<LossGroup> rows, {required bool farm}) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(note, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          for (final g in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g.name.isEmpty ? '—' : g.name,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                        farm
                            ? '${_q(g.birds)} birds · died at farm ${_q(g.deadFarm)} · on the way ${_q(g.deadTransit)}'
                            : '${g.count} cycle(s) · ${_q(g.birds)} birds · ${_q(g.dead)} dead',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ]),
                ),
                _chip('Dead ${_pct(g.mortalityPct)}',
                    fg: _tone(g.mortalityPct, _mortAmber, _mortRed),
                    bg: _toneBg(g.mortalityPct, _mortAmber, _mortRed)),
                if (!farm) ...[
                  const SizedBox(width: 6),
                  _chip('Shrink ${_pct(g.shrinkagePct)}',
                      fg: _tone(g.shrinkagePct, _shrinkAmber, _shrinkRed),
                      bg: _toneBg(g.shrinkagePct, _shrinkAmber, _shrinkRed)),
                ],
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _cycleCard(LossCycle c) {
    final status = switch (c.status) {
      'complete' => ('Complete', AppColors.primary, AppColors.primaryLight),
      'partial' => ('Sales partly entered', AppColors.amber, AppColors.amberLight),
      'waiting_sales' => ('Waiting for sales', AppColors.amber, AppColors.amberLight),
      _ => ('No purchase entered', AppColors.textMuted, AppColors.bgPage),
    };
    final route = [
      if (c.farms.isNotEmpty) c.farms.join(', '),
      if (c.customers.isNotEmpty) c.customers.join(', '),
    ].join('  →  ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${_day(c.date)} · ${c.driverName}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            _chip(status.$1, fg: status.$2, bg: status.$3),
          ]),
          if (route.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(route,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 8),
          _kv('Bought', '${_q(c.purchasedBirds)} birds · ${_q(c.purchasedKg)} kg'),
          _kv('Sold', c.soldBirds == 0 && c.soldKg == 0
              ? '—'
              : '${_q(c.soldBirds)} birds · ${_q(c.soldKg)} kg'),
          _kv('Dead', 'farm ${_q(c.deadFarm)} · way ${_q(c.deadTransit)} · customer ${_q(c.deadCustomer)}'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _chip('Mortality ${_pct(c.mortalityPct)}',
                fg: _tone(c.mortalityPct, _mortAmber, _mortRed),
                bg: _toneBg(c.mortalityPct, _mortAmber, _mortRed)),
            if (c.isComplete)
              _chip('Shrinkage ${_pct(c.shrinkagePct)} (${_q(c.liveLossKg)} kg)',
                  fg: _tone(c.shrinkagePct, _shrinkAmber, _shrinkRed),
                  bg: _toneBg(c.shrinkagePct, _shrinkAmber, _shrinkRed)),
          ]),
          if (c.isComplete && c.deadEstKg > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                  'Weight difference ${_q(c.lossKg)} kg = dead birds ≈ ${_q(c.deadEstKg)} kg + live birds ${_q(c.liveLossKg)} kg',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('Mortality & shrinkage'),
        actions: [
          IconButton(
              tooltip: 'How it is calculated',
              icon: const Icon(Icons.info_outline_rounded),
              onPressed: _help),
          IconButton(
              tooltip: 'Pick dates',
              icon: const Icon(Icons.date_range_rounded),
              onPressed: _pickRange),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Row(children: [
              Expanded(
                child: Text('${_day(_iso(_range.start))}  to  ${_day(_iso(_range.end))}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              TextButton(onPressed: () => _quick(7), child: const Text('7 days')),
              TextButton(onPressed: () => _quick(30), child: const Text('30 days')),
            ]),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              )
            else ...[
              _summary(),
              _groupCard('By driver', 'Complete cycles only', _r.byDriver, farm: false),
              _groupCard('By farm', 'Birds that died at the farm or on the way', _r.byFarm,
                  farm: true),
              const Padding(
                padding: EdgeInsets.fromLTRB(2, 4, 2, 8),
                child: Text('Day by day',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              if (_r.cycles.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Nothing entered in these dates.'),
                ),
              for (final c in _r.cycles) _cycleCard(c),
            ],
          ],
        ),
      ),
    );
  }
}
