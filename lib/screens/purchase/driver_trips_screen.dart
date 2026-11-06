import 'package:flutter/material.dart';

import '../../models/driver_trip_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_trip_service.dart';
import '../../theme.dart';

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _rs(double v) =>
    '${v < 0 ? '-' : ''}₹${v.abs().toStringAsFixed(v.abs() == v.abs().roundToDouble() ? 0 : 2)}';
String _q(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);

/// Admin / wholesale accountant: profit per driver trip (a driver's day) over a date range.
class DriverTripsScreen extends StatefulWidget {
  const DriverTripsScreen({super.key});

  @override
  State<DriverTripsScreen> createState() => _DriverTripsScreenState();
}

class _DriverTripsScreenState extends State<DriverTripsScreen> {
  DateTimeRange _range = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 6)),
    end: DateTime.now(),
  );
  TripTotals _totals = const TripTotals();
  List<DriverTrip> _trips = [];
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
      final r = await DriverTripService.load(_iso(_range.start), _iso(_range.end));
      if (mounted) {
        setState(() {
          _totals = r.totals;
          _trips = r.trips;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load trips');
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

  Widget _kv(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k),
          const SizedBox(width: 12),
          Expanded(
            child: Text(v,
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color)),
          ),
        ]),
      );

  Widget _totalsCard() => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_totals.completeTrips} complete of ${_totals.trips} trips',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const Text('Totals count complete trips only',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            _kv('Sales', _rs(_totals.saleAmount)),
            _kv('Purchases', '- ${_rs(_totals.purchaseCost)}'),
            _kv('Driver expenses', '- ${_rs(_totals.driverExpenses)}'),
            const Divider(),
            _kv('Profit', _rs(_totals.profit),
                bold: true, color: _totals.profit < 0 ? Colors.red : null),
            if (_totals.soldKg > 0) _kv('Per kg', _rs(_totals.profit / _totals.soldKg)),
            if (_totals.soldBirds > 0) _kv('Per bird', _rs(_totals.profit / _totals.soldBirds)),
          ]),
        ),
      );

  Widget _tripCard(DriverTrip t) {
    final deadTotal = t.deadAtFarm + t.deadInTransit + t.deadAtCustomer;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ExpansionTile(
        title: Text('${t.driverName} · ${t.date}',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          t.complete
              ? 'Profit ${_rs(t.profit)}'
              : 'Incomplete: ${t.pendingPurchases} purchase(s) not verified, ${t.unbilledSales} delivery(s) not billed'
                  '${t.purchaseCount == 0 ? ', no purchase entry' : ''}${t.saleCount == 0 ? ', no delivery entry' : ''}',
          style: TextStyle(
              color: t.complete ? (t.profit < 0 ? Colors.red : null) : Colors.orange.shade800),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          if (t.vehicles.isNotEmpty) _kv('Vehicle', t.vehicles.join(', ')),
          if (t.farms.isNotEmpty) _kv('Farm(s)', t.farms.join(', ')),
          if (t.customers.isNotEmpty) _kv('Customer(s)', t.customers.join(', ')),
          const Divider(),
          _kv('Bought', '${_q(t.purchasedKg)} kg · ${_q(t.purchasedBirds)} birds'),
          _kv('Sold', '${_q(t.soldKg)} kg · ${_q(t.soldBirds)} birds'),
          _kv('Sale amount', _rs(t.saleAmount)),
          _kv('Purchase cost', '- ${_rs(t.purchaseCost)}'),
          _kv('Driver expenses', '- ${_rs(t.driverExpenses)}'),
          const Divider(),
          _kv(t.complete ? 'Profit' : 'Profit so far (incomplete)', _rs(t.profit),
              bold: true,
              color: !t.complete ? Colors.orange.shade800 : (t.profit < 0 ? Colors.red : null)),
          if (t.soldKg > 0) _kv('Profit per kg', _rs(t.profitPerKg)),
          if (t.soldBirds > 0) _kv('Profit per bird', _rs(t.profitPerBird)),
          const Divider(),
          if (t.km > 0) _kv('Distance', '${_q(t.km)} km'),
          _kv('Shrinkage', '${_q(t.shrinkageKg)} kg (${t.shrinkagePct.toStringAsFixed(2)}%)'),
          if (deadTotal > 0)
            _kv('Dead birds',
                'farm ${_q(t.deadAtFarm)} · transit ${_q(t.deadInTransit)} · customer ${_q(t.deadAtCustomer)}'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Trip profit'), actions: [
        TextButton.icon(
          onPressed: _pickRange,
          icon: const Icon(Icons.date_range_outlined, size: 18),
          label: Text('${_iso(_range.start).substring(5)} → ${_iso(_range.end).substring(5)}'),
        ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    _totalsCard(),
                    if (_trips.isEmpty) const Center(child: Text('No driver trips in this range')),
                    for (final t in _trips) _tripCard(t),
                  ]),
                ),
    );
  }
}