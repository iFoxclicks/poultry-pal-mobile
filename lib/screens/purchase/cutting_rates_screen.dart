import 'package:flutter/material.dart';
import '../../utils/table_excel.dart';
import '../../models/purchase_models.dart';
import '../../services/purchase_entry_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';

/// Web "Enter Cutting Rate" page, laid out for a phone: one card per supplier.
class CuttingRatesScreen extends StatefulWidget {
  const CuttingRatesScreen({super.key});

  @override
  State<CuttingRatesScreen> createState() => _CuttingRatesScreenState();
}

typedef _Row = ({PurchaseEntry bill, int idx, PurchaseLine line});

class _CuttingRatesScreenState extends State<CuttingRatesScreen> {
  List<PurchaseEntry> _bills = [];
  final Map<String, String> _drafts = {}; // "billId|idx" -> typed rate
  bool _loading = true, _saving = false, _pendingOnly = true;
  String _query = '';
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
      final res = await PurchaseEntryService.load(scope: 'wholesale');
      if (mounted) _bills = res.entries;
    } catch (e) {
      _error = 'Could not load purchase bills';
    }
    if (mounted) setState(() => _loading = false);
  }

  String _key(_Row r) => '${r.bill.id}|${r.idx}';
  double _saved(_Row r) => asDouble(r.line.extra['cuttingRate']);
  String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  /// Once a cutting rate replaces `rate`, the paper rate lives in rateMasterRate.
  double _paper(_Row r) {
    final master = asDouble(r.line.extra['rateMasterRate']);
    if (master > 0) return master;
    return _saved(r) > 0 ? 0 : asDouble(r.line.rate);
  }

  /// Exports what is on screen: same filter, search and typed rates.
  Future<void> _export(List<_Row> rows) async {
    try {
      await exportExcel('Cutting rates', const [
        'Supplier', 'Date', 'Bill No', 'Item', 'Size', 'Paper Rate', 'Cutting Rate'
      ], [
        for (final r in rows)
          [
            r.bill.party,
            r.bill.dateTo.split('-').reversed.join('-'),
            r.bill.ref,
            r.line.itemName,
            r.line.size,
            _paper(r) > 0 ? _paper(r) : '—',
            asDouble(_drafts[_key(r)] ?? _saved(r)) > 0
                ? asDouble(_drafts[_key(r)] ?? _saved(r))
                : 'Not entered',
          ]
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Excel file saved')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not save the Excel file. Try again.')));
      }
    }
  }

  List<_Row> get _rows => [
        for (final b in _bills)
          for (var i = 0; i < b.lines.length; i++) (bill: b, idx: i, line: b.lines[i])
      ];

  List<_Row> get _changed => _rows
      .where((r) =>
          _drafts.containsKey(_key(r)) && asDouble(_drafts[_key(r)]) != _saved(r))
      .toList();

  Future<void> _save() async {
    final perBill = <String, List<_Row>>{};
    for (final r in _changed) {
      perBill.putIfAbsent(r.bill.id, () => []).add(r);
    }
    setState(() => _saving = true);
    var message = 'Cutting rates saved';
    try {
      for (final entry in perBill.entries) {
        await PurchaseEntryService.saveCuttingRates(entry.key, [
          for (final r in entry.value)
            {
              'idx': r.idx,
              'itemName': r.line.itemName.trim(),
              'size': r.line.size.trim(),
              'rate': asDouble(_drafts[_key(r)]),
            }
        ]);
        for (final r in entry.value) {
          _drafts.remove(_key(r)); // saved, so a retry skips it
        }
      }
    } catch (e) {
      message = 'Could not save: $e';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    setState(() => _saving = false);
    await _load();
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved rates?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<_Row>>{};
    for (final r in _rows) {
      if (_pendingOnly && _saved(r) > 0) continue;
      if (!matchesQuery(_query, [r.bill.party, r.bill.ref, r.line.itemName, r.line.size, r.bill.dateTo])) {
        continue;
      }
      groups.putIfAbsent(r.bill.party.isEmpty ? '—' : r.bill.party, () => []).add(r);
    }
    final names = groups.keys.toList()..sort();
    final count = _changed.length;

    return PopScope(
      canPop: count == 0 && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Cutting Rates'), actions: [
          IconButton(
            tooltip: 'Export to Excel',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: names.isEmpty
                ? null
                : () => _export([for (final n in names) ...groups[n]!]),
          ),
        ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    TextButton(onPressed: _load, child: Text('$_error. Tap to retry')),
                  SearchField(
                    hint: 'Search supplier, bill, item or size',
                    initialValue: _query,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Pending only'),
                    value: _pendingOnly,
                    onChanged: (v) => setState(() => _pendingOnly = v),
                  ),
                  if (names.isEmpty && _error == null)
                    const EmptyState(
                        icon: Icons.check_circle_outline_rounded,
                        message: 'No lines to show'),
                  for (final name in names) ...[
                    AppCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        for (final r in groups[name]!) _line(r),
                      ]),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                16, 8, 16, 10 + MediaQuery.of(context).viewInsets.bottom),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: count == 0 || _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save ($count)'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(_Row r) {
    final paper = _paper(r);
    final saved = _saved(r);
    return Padding(
      key: ValueKey(_key(r)),
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.line.itemName} ${r.line.size}'.trim(),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${r.bill.dateTo} · Bill ${r.bill.ref} · ${_num(r.line.kg)} kg · Paper ${paper > 0 ? '₹${_num(paper)}' : '—'}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          ]),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 96,
          child: TextFormField(
            initialValue: _drafts[_key(r)] ?? (saved > 0 ? _num(saved) : ''),
            enabled: !_saving,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Cut ₹', isDense: true),
            onChanged: (v) => setState(() => _drafts[_key(r)] = v.trim()),
          ),
        ),
      ]),
    );
  }
}