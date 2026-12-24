import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/group_master_models.dart';
import '../../services/api_client.dart';
import '../../services/group_master_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import 'group_item_sheet.dart';

// Group Master — party-wise item rates across slots (same as the web page).
// Pick a party, filter by slot, search, add / edit / delete items, or "Edit All".
class GroupMasterScreen extends StatefulWidget {
  const GroupMasterScreen({super.key});

  @override
  State<GroupMasterScreen> createState() => _GroupMasterScreenState();
}

class _GroupMasterScreenState extends State<GroupMasterScreen> {
  static const _slots = ['slot1', 'slot2', 'slot3'];
  final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  GroupMasterData _data = const GroupMasterData();
  bool _loading = true;
  String? _error;

  String? _party;
  String _slot = 'all';
  String _query = '';

  bool _bulk = false;
  bool _savingBulk = false;
  final Map<String, Map<String, TextEditingController>> _ctl = {};
  final Map<String, String> _bulkStock = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _disposeCtl();
    super.dispose();
  }

  void _disposeCtl() {
    for (final m in _ctl.values) {
      for (final c in m.values) {
        c.dispose();
      }
    }
    _ctl.clear();
    _bulkStock.clear();
  }

  Future<void> _load() async {
    try {
      final d = await GroupMasterService.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
        if (_party != null && !d.parties.any((p) => p.name == _party)) _party = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load Group Master';
        _loading = false;
      });
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  String _slotLabel(String s) => 'Slot ${s.replaceAll('slot', '')}';

  List<GmGroup> get _partyItems =>
      _data.groups.where((g) => g.party == _party).toList();

  List<GmGroup> get _filtered {
    var r = _partyItems;
    if (_slot != 'all') r = r.where((g) => g.slot == _slot).toList();
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) {
      r = r
          .where((g) =>
              g.itemName.toLowerCase().contains(q) ||
              g.itemCode.toLowerCase().contains(q) ||
              g.stockType.toLowerCase().contains(q))
          .toList();
    }
    return r;
  }

  void _setBulk(bool on) {
    setState(() {
      _bulk = on;
      _disposeCtl();
    });
  }

  Future<void> _pickParty() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _PartyPicker(parties: _data.parties, selected: _party),
    );
    if (picked == null) return;
    if (mounted) setState(() {
      _party = picked.isEmpty ? null : picked;
      _slot = 'all';
      _query = '';
      _bulk = false;
      _disposeCtl();
    });
  }

  Future<void> _openForm({GmGroup? editing}) async {
    final saved = await showGroupItemSheet(
      context,
      parties: _data.parties.map((p) => p.name).toList(),
      stockTypes: _data.stockTypes,
      cuttingNames: _data.cuttingNames,
      party: _party,
      slot: _slot == 'all' ? 'slot1' : _slot,
      editing: editing,
      suggestedCode: (editing == null && _party != null)
          ? nextItemCode(_partyItems.map((g) => g.itemCode))
          : null,
    );
    if (saved != null) {
      _snack(editing == null ? 'Item added' : 'Item updated');
      await _load();
    }
  }

  Future<void> _delete(GmGroup g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete item'),
        content: Text('Delete "${g.itemName}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await GroupMasterService.delete(g.id);
      _snack('Item deleted');
      await _load();
    } catch (e) {
      _snack(e is ApiException ? e.message : 'Could not delete the item');
    }
  }

  // ── Bulk edit ────────────────────────────────────────────────
  TextEditingController _c(GmGroup g, String field) {
    final m = _ctl.putIfAbsent(g.id, () => {});
    return m.putIfAbsent(field, () {
      switch (field) {
        case 'code':
          return TextEditingController(text: g.itemCode);
        case 'name':
          return TextEditingController(text: g.itemName);
        case 'conv':
          return TextEditingController(
              text: g.conversionPercent > 0 ? _fmt(g.conversionPercent) : '');
        default:
          return TextEditingController(text: g.rate != 0 ? _fmt(g.rate) : '');
      }
    });
  }

  String _stockOf(GmGroup g) => _bulkStock[g.id] ?? g.stockType;

  bool _edited(GmGroup g) {
    final m = _ctl[g.id];
    if (m == null && !_bulkStock.containsKey(g.id)) return false;
    final name = m?['name']?.text.trim() ?? g.itemName;
    final code = m?['code']?.text.trim() ?? g.itemCode;
    final conv = m?['conv'] != null ? asDouble(m!['conv']!.text) : g.conversionPercent;
    final rate = m?['rate'] != null ? asDouble(m!['rate']!.text) : g.rate;
    return name != g.itemName ||
        code != g.itemCode ||
        _stockOf(g) != g.stockType ||
        (conv - g.conversionPercent).abs() > 0.0001 ||
        (rate - g.rate).abs() > 0.0001;
  }

  Future<void> _saveBulk() async {
    final changed = _filtered.where(_edited).toList();
    if (changed.isEmpty) return;
    setState(() => _savingBulk = true);
    try {
      for (final g in changed) {
        await GroupMasterService.save(
          id: g.id,
          party: g.party,
          slot: g.slot,
          itemName: (_ctl[g.id]?['name']?.text ?? g.itemName).trim(),
          itemCode: (_ctl[g.id]?['code']?.text ?? g.itemCode).trim(),
          unit: g.unit,
          stockType: _stockOf(g),
          conversionPercent:
              _ctl[g.id]?['conv'] != null ? asDouble(_ctl[g.id]!['conv']!.text) : g.conversionPercent,
          rate: _ctl[g.id]?['rate'] != null ? asDouble(_ctl[g.id]!['rate']!.text) : g.rate,
        );
      }
      _snack('${changed.length} item${changed.length == 1 ? '' : 's'} updated');
      _setBulk(false);
      await _load();
    } catch (e) {
      _snack(e is ApiException ? e.message : 'Could not save the changes');
    } finally {
      if (mounted) setState(() => _savingBulk = false);
    }
  }

  // ── UI ───────────────────────────────────────────────────────
  Widget _slotChips() {
    final base = _partyItems;
    return FilterChipRow<String>(
      value: _slot,
      onChanged: (v) => setState(() {
        _slot = v;
        _bulk = false;
        _disposeCtl();
      }),
      options: [
        SegmentOption(value: 'all', label: 'All slots (${base.length})'),
        for (final s in _slots)
          SegmentOption(
              value: s, label: '${_slotLabel(s)} (${base.where((g) => g.slot == s).length})'),
      ],
    );
  }

  Widget _money3(String label, String value, {bool bold = false}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: AppColors.textPrimary)),
        ]),
      );

  Widget _card(GmGroup g) {
    final total = g.baseRate + g.rate;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(g.itemCode.isEmpty ? g.itemName : '#${g.itemCode} · ${g.itemName}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
            if (_slot == 'all')
              StatusPill(
                  label: _slotLabel(g.slot), fg: AppColors.blue, bg: AppColors.blueLight),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_rounded, size: 19, color: AppColors.blue),
              onPressed: () => _openForm(editing: g),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
              onPressed: () => _delete(g),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 8),
            child: Text(
              '${g.stockType.isEmpty ? 'No stock type' : g.stockType} · '
              '${g.unit == 'piece' ? 'Piece' : 'Kg'} · Conv ${g.conversionPercent.toStringAsFixed(2)}%',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(children: [
              _money3('Base', _money.format(g.baseRate)),
              _money3('Group', _money.format(g.rate)),
              _money3('Total', _money.format(total), bold: true),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bulkCard(GmGroup g) {
    final stockOptions = [..._data.stockTypes];
    if (g.stockType.isNotEmpty && !stockOptions.contains(g.stockType)) {
      stockOptions.add(g.stockType);
    }
    final rate = asDouble(_c(g, 'rate').text);
    final base = _data.baseRates[_stockOf(g)] ?? g.baseRate;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        color: _edited(g) ? AppColors.amberLight : AppColors.card,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_slot == 'all')
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${_slotLabel(g.slot)} · ${g.unit == 'piece' ? 'Piece' : 'Kg'}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
            ),
          Row(children: [
            SizedBox(
              width: 90,
              child: TextField(
                  controller: _c(g, 'code'),
                  onChanged: (_) => setState(() {}),
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Code')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                  controller: _c(g, 'name'),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Item')),
            ),
          ]),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _stockOf(g).isEmpty ? null : _stockOf(g),
            isExpanded: true,
            items: [for (final s in stockOptions) DropdownMenuItem(value: s, child: Text(s))],
            onChanged: (v) => setState(() => _bulkStock[g.id] = v ?? ''),
            decoration: const InputDecoration(labelText: 'Stock'),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _c(g, 'conv'),
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Conv %'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _c(g, 'rate'),
                onChanged: (_) => setState(() {}),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(labelText: 'Group ₹'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Text('Base ${_money.format(base)} · Total ${_money.format(base + rate)}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _party == null ? const <GmGroup>[] : _filtered;
    final editedCount = _bulk ? items.where(_edited).length : 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Master'),
        actions: [
          if (_party != null && _bulk) ...[
            TextButton(onPressed: _savingBulk ? null : () => _setBulk(false), child: const Text('Cancel')),
            TextButton(
              onPressed: editedCount == 0 || _savingBulk ? null : _saveBulk,
              child: Text(_savingBulk ? 'Saving…' : 'Save${editedCount > 0 ? ' ($editedCount)' : ''}'),
            ),
          ] else if (_party != null && items.isNotEmpty)
            TextButton.icon(
              onPressed: () => _setBulk(true),
              icon: const Icon(Icons.edit_note_rounded, size: 20),
              label: const Text('Edit All'),
            ),
        ],
      ),
      floatingActionButton: _party != null && !_bulk
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Item'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshableList(
              onRefresh: _load,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  ),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: _pickParty,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      child: Row(children: [
                        const Icon(Icons.groups_rounded, size: 20, color: AppColors.textMuted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_party ?? 'Select a party',
                              style: TextStyle(
                                  fontWeight: _party == null ? FontWeight.w500 : FontWeight.w700,
                                  color: _party == null ? AppColors.textMuted : AppColors.textPrimary)),
                        ),
                        const Icon(Icons.keyboard_arrow_down_rounded),
                      ]),
                    ),
                  ),
                ),
                if (_party == null)
                  const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      message: 'Select a party above to view its items')
                else ...[
                  const SizedBox(height: 12),
                  _slotChips(),
                  const SizedBox(height: 10),
                  SearchField(
                      hint: 'Search code, item or stock type',
                      onChanged: (v) => setState(() {
                            _query = v;
                            _bulk = false;
                            _disposeCtl();
                          })),
                  ResultSummary('${items.length} item${items.length == 1 ? '' : 's'}'),
                  if (items.isEmpty)
                    EmptyState(
                      icon: Icons.inventory_2_outlined,
                      message: (_slot != 'all' || _query.isNotEmpty)
                          ? 'No items match your filters'
                          : 'No items for $_party yet',
                      hint: 'Tap Add Item to create one',
                    )
                  else
                    for (final g in items) _bulk ? _bulkCard(g) : _card(g),
                ],
              ],
            ),
    );
  }
}

class _PartyPicker extends StatefulWidget {
  final List<GmParty> parties;
  final String? selected;
  const _PartyPicker({required this.parties, this.selected});

  @override
  State<_PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends State<_PartyPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.parties
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.phone.contains(q))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: SearchField(hint: 'Search parties…', onChanged: (v) => setState(() => _q = v)),
          ),
          if (widget.selected != null)
            ListTile(
              dense: true,
              title: const Text('Clear selection', style: TextStyle(color: AppColors.textMuted)),
              onTap: () => Navigator.pop(context, ''),
            ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No parties match'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final sel = p.name == widget.selected;
                      return ListTile(
                        title: Text(p.name,
                            style: TextStyle(fontWeight: sel ? FontWeight.w800 : FontWeight.w500)),
                        subtitle: Text(p.type),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${p.itemCount} items',
                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                          if (sel) const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Icon(Icons.check_rounded, size: 18, color: AppColors.primary),
                          ),
                        ]),
                        onTap: () => Navigator.pop(context, p.name),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}