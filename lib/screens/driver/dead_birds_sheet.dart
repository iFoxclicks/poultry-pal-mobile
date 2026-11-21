import 'package:flutter/material.dart';
import '../../models/driver_purchase_models.dart';
import '../../models/driver_sale_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_loss_service.dart';
import '../../services/driver_sale_service.dart';
import '../../theme.dart';

// ──────────────────────────────────────────────────────────────────
// "Dead birds" quick update for the DRIVER.
// He only types how many birds died (big + / - buttons). No percentages,
// no weights lost, nothing else is shown to him: only the accountant and
// admin see mortality % and shrinkage.
// ──────────────────────────────────────────────────────────────────

String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// Purchase entry: birds that died at the farm / on the way.
Future<void> showPurchaseDeadSheet(BuildContext context, DriverDraft e) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _DeadSheet(
      title: 'Dead birds',
      tamil: 'இறந்த கோழிகள்',
      subtitle: [e.farm, e.vendorName].where((s) => s.isNotEmpty).join(' · '),
      fields: [
        _DeadField('Died at the farm', 'பண்ணையில்', e.deadAtFarm),
        _DeadField('Died on the way', 'வழியில்', e.deadInTransit),
      ],
      onSave: (v, kg) => DriverLossService.setPurchaseDead(e.id, v[0], v[1]),
    ),
  );
  if (ok == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Dead birds saved')));
  }
}

/// Delivery entry: birds that died / were rejected at the customer.
Future<void> showSaleDeadSheet(BuildContext context, DriverSaleDraft e) async {
  final current = e.mortality > e.deadAtCustomer ? e.mortality : e.deadAtCustomer;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _DeadSheet(
      title: 'Dead birds',
      tamil: 'இறந்த கோழிகள்',
      subtitle: e.customerName,
      fields: [_DeadField('Died at the customer', 'வாடிக்கையாளரிடம்', current)],
      askKg: true,
      kgInitial: e.mortalityWeight,
      onSave: (v, kg) => DriverSaleService.setMortality(e.id, e.billNo, v[0], kg),
    ),
  );
  if (ok == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Dead birds saved')));
  }
}

class _DeadField {
  final String title, tamil;
  final TextEditingController c;
  _DeadField(this.title, this.tamil, double initial)
      : c = TextEditingController(text: initial > 0 ? _n(initial) : '');
}

class _DeadSheet extends StatefulWidget {
  final String title, tamil, subtitle;
  final List<_DeadField> fields;
  final bool askKg;
  final double kgInitial;
  final Future<void> Function(List<double> values, double kg) onSave;

  const _DeadSheet({
    required this.title,
    required this.tamil,
    required this.subtitle,
    required this.fields,
    required this.onSave,
    this.askKg = false,
    this.kgInitial = 0,
  });

  @override
  State<_DeadSheet> createState() => _DeadSheetState();
}

class _DeadSheetState extends State<_DeadSheet> {
  late final TextEditingController _kg =
      TextEditingController(text: widget.kgInitial > 0 ? _n(widget.kgInitial) : '');
  bool _saving = false;
  String _err = '';

  double _val(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  void _step(TextEditingController c, int by) {
    final v = (_val(c) + by).clamp(0, 100000).toDouble();
    setState(() => c.text = v > 0 ? _n(v) : '');
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _err = '';
    });
    try {
      await widget.onSave([for (final f in widget.fields) _val(f.c)], _val(_kg));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _err = e is ApiException ? e.message : 'Could not save. Try again.';
      });
    }
  }

  Widget _counter(_DeadField f) {
    Widget btn(IconData icon, VoidCallback onTap) => SizedBox(
          width: 56,
          height: 56,
          child: OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Icon(icon, size: 28),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${f.title}  ·  ${f.tamil}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(children: [
          btn(Icons.remove_rounded, () => _step(f.c, -1)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: f.c,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              decoration: const InputDecoration(hintText: '0'),
            ),
          ),
          const SizedBox(width: 10),
          btn(Icons.add_rounded, () => _step(f.c, 1)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${widget.title}  ·  ${widget.tamil}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ]),
            if (widget.subtitle.isNotEmpty)
              Text(widget.subtitle,
                  style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 4),
            const Text('How many birds died? Leave blank if none.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
            const SizedBox(height: 14),
            for (final f in widget.fields) _counter(f),
            if (widget.askKg) ...[
              TextField(
                controller: _kg,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Weight of dead birds (kg) - optional',
                  prefixIcon: Icon(Icons.scale_outlined),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (_err.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_err, style: const TextStyle(color: AppColors.red)),
              ),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_rounded),
                label: Text(_saving ? 'Saving…' : 'Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
