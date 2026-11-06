import 'package:flutter/material.dart';

import '../../models/driver_cash_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_cash_service.dart';
import '../../theme.dart';

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _rs(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
String _err(Object e) => e is ApiException ? e.message : 'Something went wrong';

/// Shared by the driver tab and the manager screen: one driver's day in rupees.
class CashSummaryCard extends StatelessWidget {
  final DriverCashSummary s;
  final List<Widget> actions;
  const CashSummaryCard({super.key, required this.s, this.actions = const []});

  Widget _row(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(k)),
          Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final h = s.handover;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (s.driverName.isNotEmpty)
            Text(s.driverName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 6),
          _row('Cash given to driver', _rs(s.cashGiven)),
          _row('Collected from customers', _rs(s.cashCollected)),
          _row('Paid to farms', '- ${_rs(s.paidToFarm)}'),
          _row('Trip expenses', '- ${_rs(s.tripExpenses)}'),
          const Divider(),
          _row('Cash in hand (expected)', _rs(s.expected), bold: true),
          if (h != null) ...[
            const Divider(),
            _row('Counted by driver', _rs(h.countedCash)),
            _row('Difference', _rs(h.difference), bold: h.difference != 0),
            _row('Handover', h.isConfirmed ? 'Confirmed by ${h.confirmedByName}' : 'Waiting for confirmation'),
            if (h.note.isNotEmpty) _row('Note', h.note),
          ],
          ...actions,
        ]),
      ),
    );
  }
}

/// Driver tab: today's cash position and the end-of-day handover.
class DriverCashScreen extends StatefulWidget {
  const DriverCashScreen({super.key});

  @override
  State<DriverCashScreen> createState() => _DriverCashScreenState();
}

class _DriverCashScreenState extends State<DriverCashScreen> {
  DateTime _date = DateTime.now();
  DriverCashSummary? _s;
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
      final s = await DriverCashService.loadMine(_iso(_date));
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: _date,
        firstDate: DateTime(2024),
        lastDate: DateTime.now());
    if (d != null) {
      _date = d;
      _load();
    }
  }

  Future<void> _handover() async {
    final amount = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hand over cash'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Cash counted in hand (₹)'),
          ),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit')),
        ],
      ),
    );
    final counted = double.tryParse(amount.text.trim());
    if (ok != true) return;
    if (counted == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the cash counted')));
      return;
    }
    try {
      await DriverCashService.handover(_iso(_date), counted, note.text.trim());
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_err(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('My cash'), actions: [
        TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(_iso(_date))),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (s != null)
                      CashSummaryCard(s: s, actions: [
                        if (s.handover == null || !s.handover!.isConfirmed) ...[
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: _handover,
                            icon: const Icon(Icons.payments_outlined),
                            label: Text(s.handover == null ? 'Hand over cash' : 'Update handover'),
                          ),
                        ],
                      ]),
                  ]),
                ),
    );
  }
}
