import 'package:flutter/material.dart';
import '../../models/wholesale_models.dart';
import '../../services/wholesale_service.dart';

/// Big / Small rate +/- (₹/kg) for every wholesale customer.
class CustomerRatesScreen extends StatefulWidget {
  const CustomerRatesScreen({super.key, required this.mode, required this.customers});
  final String mode;
  final List<WsCustomer> customers;

  @override
  State<CustomerRatesScreen> createState() => _CustomerRatesScreenState();
}

class _CustomerRatesScreenState extends State<CustomerRatesScreen> {
  late final List<WsCustomer> _all = widget.customers
      .where((c) => c.type == 'Wholesale Customer')
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  late final _big = {for (final c in _all) c.id: _field(c.rateAdjustmentBig)};
  late final _small = {for (final c in _all) c.id: _field(c.rateAdjustmentSmall)};
  String _query = '';
  bool _saving = false;

  TextEditingController _field(double v) => TextEditingController(
      text: v == 0 ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v'));

  double _value(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  @override
  void dispose() {
    for (final c in [..._big.values, ..._small.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    // Send only the rows that changed.
    final changed = [
      for (final c in _all)
        if (_value(_big[c.id]!) != c.rateAdjustmentBig ||
            _value(_small[c.id]!) != c.rateAdjustmentSmall)
          {
            'id': c.id,
            'rateAdjustmentBig': _value(_big[c.id]!),
            'rateAdjustmentSmall': _value(_small[c.id]!),
          }
    ];
    if (changed.isEmpty) return Navigator.pop(context);
    setState(() => _saving = true);
    try {
      await WholesaleService.saveCustomerRates(widget.mode, changed);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save rates: $e')));
    }
  }

  Widget _box(TextEditingController c, String label) => Expanded(
        child: TextField(
          controller: c,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(labelText: label, hintText: '0'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rows =
        _all.where((c) => c.name.toLowerCase().contains(_query)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Customer rates'), actions: [
        TextButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Search customer'),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final c = rows[i];
              return Padding(
                key: ValueKey(c.id),
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(children: [
                    _box(_big[c.id]!, 'Big +/-'),
                    const SizedBox(width: 10),
                    _box(_small[c.id]!, 'Small +/-'),
                  ]),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }
}
