import 'package:flutter/material.dart';
import '../../models/group_master_models.dart';
import '../../services/api_client.dart';
import '../../services/group_master_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';

/// Add / edit one Group Master item (same fields and rules as the web form).
/// Returns the saved item name, or null if cancelled.
Future<String?> showGroupItemSheet(
  BuildContext context, {
  required List<String> parties,
  required List<String> stockTypes,
  List<GmCuttingName> cuttingNames = const [],
  String? party,
  bool lockParty = false,
  String slot = 'slot1',
  bool lockSlot = false,
  GmGroup? editing,
  String? prefillName,
  String? prefillStock,
  String? suggestedCode,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _GroupItemSheet(
      parties: parties,
      stockTypes: stockTypes,
      cuttingNames: cuttingNames,
      party: party,
      lockParty: lockParty,
      slot: slot,
      lockSlot: lockSlot,
      editing: editing,
      prefillName: prefillName,
      prefillStock: prefillStock,
      suggestedCode: suggestedCode,
    ),
  );
}

class _GroupItemSheet extends StatefulWidget {
  final List<String> parties;
  final List<String> stockTypes;
  final List<GmCuttingName> cuttingNames;
  final String? party;
  final bool lockParty;
  final String slot;
  final bool lockSlot;
  final GmGroup? editing;
  final String? prefillName;
  final String? prefillStock;
  final String? suggestedCode;

  const _GroupItemSheet({
    required this.parties,
    required this.stockTypes,
    required this.cuttingNames,
    this.party,
    this.lockParty = false,
    this.slot = 'slot1',
    this.lockSlot = false,
    this.editing,
    this.prefillName,
    this.prefillStock,
    this.suggestedCode,
  });

  @override
  State<_GroupItemSheet> createState() => _GroupItemSheetState();
}

class _GroupItemSheetState extends State<_GroupItemSheet> {
  late String _party;
  late String _slot;
  late String _unit;
  late String _stockType;
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _conv;
  late final TextEditingController _rate;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _party = e?.party ?? widget.party ?? '';
    _slot = e?.slot ?? widget.slot;
    _unit = e?.unit ?? 'kg';
    _stockType = e?.stockType ?? widget.prefillStock ?? '';
    _code = TextEditingController(text: e?.itemCode ?? widget.suggestedCode ?? '');
    _name = TextEditingController(text: e?.itemName ?? widget.prefillName ?? '');
    _conv = TextEditingController(
        text: (e?.conversionPercent ?? 0) > 0 ? _fmt(e!.conversionPercent) : '');
    _rate = TextEditingController(text: (e?.rate ?? 0) != 0 ? _fmt(e!.rate) : '');
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _conv.dispose();
    _rate.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  List<String> get _stockOptions {
    final l = [...widget.stockTypes];
    if (_stockType.isNotEmpty && !l.contains(_stockType)) l.add(_stockType);
    return l;
  }

  /// Fills stock type + conversion % from a cutting-report name (same as the
  /// web form). Used both when a suggestion is tapped and when the typed name
  /// exactly matches a cutting-report name.
  void _applyCutting(GmCuttingName c) {
    String? matchedStock;
    if (c.stockType.isNotEmpty) {
      final want = c.stockType.trim().toLowerCase();
      for (final s in widget.stockTypes) {
        if (s.trim().toLowerCase() == want) {
          matchedStock = s;
          break;
        }
      }
    }
    setState(() {
      if (matchedStock != null) _stockType = matchedStock;
      if (c.conversionPercent > 0) _conv.text = _fmt(c.conversionPercent);
    });
  }

  void _pickCutting(GmCuttingName c) {
    // Programmatic text changes from Autocomplete don't fire TextField.onChanged,
    // so keep the name controller in sync here.
    _name.text = c.name;
    _applyCutting(c);
  }

  void _onNameTyped(String v) {
    _name.text = v;
    final q = v.trim().toLowerCase();
    if (q.isEmpty) return;
    for (final c in widget.cuttingNames) {
      if (c.name.trim().toLowerCase() == q) {
        _applyCutting(c);
        break;
      }
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final conv = asDouble(_conv.text);
    String? err;
    if (_party.isEmpty) {
      err = 'Select a party';
    } else if (name.isEmpty) {
      err = 'Item name is required';
    } else if (_unit == 'piece' && conv <= 0) {
      err = 'Conversion % is required for piece items (weight of one piece × 100)';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await GroupMasterService.save(
        id: widget.editing?.id,
        party: _party,
        slot: _slot,
        itemName: name,
        itemCode: _code.text.trim(),
        unit: _unit,
        stockType: _stockType,
        conversionPercent: conv,
        rate: asDouble(_rate.text),
      );
      if (mounted) Navigator.pop(context, name);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException ? e.message : 'Could not save the item';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = widget.cuttingNames;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Expanded(
                child: Text(_isEdit ? 'Edit Item' : 'Add Item',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
            ]),
            const SizedBox(height: 8),
            if (widget.lockParty)
              InputDecorator(
                decoration: const InputDecoration(labelText: 'Party'),
                child: Text(_party),
              )
            else
              DropdownButtonFormField<String>(
                value: widget.parties.contains(_party) ? _party : null,
                isExpanded: true,
                items: [
                  for (final p in widget.parties) DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (v) => setState(() => _party = v ?? ''),
                decoration: const InputDecoration(labelText: 'Party *'),
              ),
            const SizedBox(height: 14),
            if (!widget.lockSlot) ...[
              const Text('Slot', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 6),
              SegmentedControl<String>(
                value: _slot,
                onChanged: (v) => setState(() => _slot = v),
                options: const [
                  SegmentOption(value: 'slot1', label: 'Slot 1'),
                  SegmentOption(value: 'slot2', label: 'Slot 2'),
                  SegmentOption(value: 'slot3', label: 'Slot 3'),
                ],
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Item code',
                helperText: 'Type this code in the sale form to find the item',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 14),
            Autocomplete<GmCuttingName>(
              initialValue: TextEditingValue(text: _name.text),
              displayStringForOption: (o) => o.name,
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return names;
                return names.where((n) => n.name.toLowerCase().contains(q));
              },
              onSelected: _pickCutting,
              fieldViewBuilder: (ctx, ctrl, focus, _) => TextField(
                controller: ctrl,
                focusNode: focus,
                onChanged: _onNameTyped,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Item name *',
                  helperText:
                      'Pick from the list to auto-fill stock type and conversion %, or type your own',
                  helperMaxLines: 2,
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Sell by *', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const SizedBox(height: 6),
            SegmentedControl<String>(
              value: _unit,
              onChanged: (v) => setState(() => _unit = v),
              options: const [
                SegmentOption(value: 'kg', label: 'Weight (Kg)'),
                SegmentOption(value: 'piece', label: 'Piece'),
              ],
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _stockType,
              isExpanded: true,
              items: [
                const DropdownMenuItem(value: '', child: Text('None')),
                for (final s in _stockOptions) DropdownMenuItem(value: s, child: Text(s)),
              ],
              onChanged: (v) => setState(() => _stockType = v ?? ''),
              decoration: const InputDecoration(labelText: 'Stock type (optional)'),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _conv,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: _unit == 'piece' ? 'Conversion % *' : 'Conversion %',
                    helperText: _unit == 'piece'
                        ? 'Weight of one piece (50 = 0.5 kg)'
                        : 'Live weight yield %',
                    helperMaxLines: 2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _rate,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: const InputDecoration(labelText: 'Group rate (₹)'),
                ),
              ),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded, size: 18),
                label: Text(_isEdit ? 'Update Item' : 'Save Item'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}