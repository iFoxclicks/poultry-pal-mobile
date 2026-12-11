import 'package:flutter/material.dart';

import '../../models/driver_cash_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_cash_service.dart';
import '../../theme.dart';
import '../driver/driver_cash_screen.dart' show CashSummaryCard;

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _err(Object e) => e is ApiException ? e.message : 'Something went wrong';

/// Admin / wholesale accountant: give cash to drivers and confirm their end-of-day handover.
class DriverCashManageScreen extends StatefulWidget {
  const DriverCashManageScreen({super.key});

  @override
  State<DriverCashManageScreen> createState() => _DriverCashManageScreenState();
}

class _DriverCashManageScreenState extends State<DriverCashManageScreen> {
  DateTime _date = DateTime.now();
  List<DriverRef> _drivers = [];
  List<DriverCashSummary> _list = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await DriverCashService.loadAll(_iso(_date));
      if (mounted) {
        setState(() {
          _drivers = r.drivers;
          _list = r.summaries;
        });
      }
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

  Future<void> _give([String? employeeId]) async {
    var selected = employeeId ?? (_drivers.isNotEmpty ? _drivers.first.id : '');
    final amount = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Give cash to driver'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: selected.isEmpty ? null : selected,
              items: [
                for (final d in _drivers) DropdownMenuItem(value: d.id, child: Text(d.name)),
              ],
              onChanged: (v) => setD(() => selected = v ?? ''),
              decoration: const InputDecoration(labelText: 'Driver'),
            ),
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (₹)'),
            ),
            TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amt = double.tryParse(amount.text.trim()) ?? 0;
    if (selected.isEmpty || amt <= 0) return _toast('Choose a driver and enter an amount');
    try {
      await DriverCashService.give(selected, _iso(_date), amt, note.text.trim());
      await _load();
    } catch (e) {
      _toast(_err(e));
    }
  }

  Future<void> _confirm(DriverCashSummary s) async {
    try {
      final returned = await DriverCashService.confirm(s.employeeId, s.date);
      if (mounted && returned > 0) {
        _toast('₹${returned.toStringAsFixed(2)} returned to the Cash account');
      }
      await _load();
    } catch (e) {
      _toast(_err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Driver cash'), actions: [
        TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(_iso(_date))),
      ]),
      floatingActionButton: _drivers.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _give(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Give cash'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (_list.isEmpty) const Center(child: Text('No active drivers found')),
                    for (final s in _list)
                      CashSummaryCard(s: s, actions: [
                        const SizedBox(height: 10),
                        Wrap(spacing: 8, children: [
                          OutlinedButton(
                              onPressed: () => _give(s.employeeId), child: const Text('Give cash')),
                          if (s.handover != null && !s.handover!.isConfirmed)
                            FilledButton(
                                onPressed: () => _confirm(s), child: const Text('Confirm handover')),
                        ]),
                      ]),
                    const SizedBox(height: 80),
                  ]),
                ),
    );
  }
}
