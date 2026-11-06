import os, sys
ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
FL = os.path.join(ROOT, 'lib') + os.sep
failed = []

def edit(path, pairs):
    raw = open(path, 'rb').read().decode('utf-8')
    crlf = '\r\n' in raw
    t = raw.replace('\r\n', '\n')
    for i, (old, new, cnt) in enumerate(pairs):
        n = t.count(old)
        if n != cnt:
            failed.append(f'{os.path.basename(path)} edit #{i}: expected {cnt} match, found {n}: {old[:70]!r}')
            continue
        t = t.replace(old, new)
    open(path, 'wb').write((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))

# ───────────────────────── MODEL ─────────────────────────
edit(FL + 'models/driver_sale_models.dart', [
("class DriverSaleItem {\n",
r'''/// One line of the weighing table on the delivery bill: [boxes] boxes weighing [kg] together.
class SaleWeigh {
  final double boxes;
  final double kg;
  const SaleWeigh({this.boxes = 0, this.kg = 0});

  factory SaleWeigh.fromJson(Map<String, dynamic> j) =>
      SaleWeigh(boxes: asDouble(j['boxes']), kg: asDouble(j['kg']));

  Map<String, dynamic> toJson() => {'boxes': boxes, 'kg': kg};
}

class DriverSaleItem {
''', 1),
("  final List<String> slipIds; // Weight slip IDs for this item\n",
 "  final List<String> slipIds; // Weight slip IDs for this item\n  final List<SaleWeigh> weighs; // bill lines: boxes + weight\n  final double boxWeight; // empty weight of ONE box (kg)\n", 1),
("    this.noOfTare = 0,\n    this.slipIds = const [],\n",
 "    this.noOfTare = 0,\n    this.slipIds = const [],\n    this.weighs = const [],\n    this.boxWeight = 0,\n", 1),
("        noOfTare: asDouble(j['noOfTare']),\n        slipIds:",
 r'''        noOfTare: asDouble(j['noOfTare']),
        boxWeight: asDouble(j['boxWeight']),
        weighs: j['weighs'] is List
            ? (j['weighs'] as List)
                .whereType<Map<String, dynamic>>()
                .map(SaleWeigh.fromJson)
                .toList()
            : const [],
        slipIds:''', 1),
("        if (noOfTare > 0) 'noOfTare': noOfTare,\n",
 "        if (noOfTare > 0) 'noOfTare': noOfTare,\n        if (boxWeight > 0) 'boxWeight': boxWeight,\n        if (weighs.isNotEmpty) 'weighs': weighs.map((w) => w.toJson()).toList(),\n", 1),
("  final String vehicleNo;\n  final String driverName;\n  final List<DriverSaleItem> items;\n", "  final String vehicleNo;\n  final String driverName;\n  final String startTime; // \"HH:mm\"\n  final String closeTime; // \"HH:mm\"\n  final List<DriverSaleItem> items;\n", 1),
("    this.vehicleNo = '',\n    this.driverName = '',\n    this.items = const [],\n", "    this.vehicleNo = '',\n    this.driverName = '',\n    this.startTime = '',\n    this.closeTime = '',\n    this.items = const [],\n", 1),
("      driverName: asString(j['driverName']),\n", "      driverName: asString(j['driverName']),\n      startTime: asString(j['startTime']),\n      closeTime: asString(j['closeTime']),\n", 1),
])

# ───────────────────────── SALES SCREEN ─────────────────────────
S = FL + 'screens/driver/driver_sale_screen.dart'

HELPERS = r'''  // ── Line-by-line weighing (same as the paper bill) ─────────────────
  /// Boxes + weight lines -> total weight, boxes, empty weight and net (birds) weight.
  void _recalcRows(_SLine l) {
    final used = l.rows.where((r) => r.w > 0).toList();
    final boxes = used.fold(0.0, (s, r) => s + r.b);
    final total = used.fold(0.0, (s, r) => s + r.w);
    final perBox = double.tryParse(l.boxWeight.text.trim()) ?? 0;
    final empty = boxes * perBox;
    final net = total - empty;
    String fmt(double v) => v > 0 ? _qty(double.parse(v.toStringAsFixed(2))) : '';
    l.box.text = fmt(boxes);
    l.load.text = fmt(total);
    l.empty.text = fmt(empty);
    l.kg.text = fmt(net);
    setState(() {});
  }

  /// New line: boxes are copied from the line above (usually 5), so he only types the weight.
  void _addRow(_SLine l) {
    final r = _WRow();
    r.boxes.text = l.rows.isNotEmpty ? l.rows.last.boxes.text : '5';
    setState(() => l.rows.add(r));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) r.kgFocus.requestFocus();
    });
  }

  Widget _bigNum(
    TextEditingController c, {
    String? label,
    String? hint,
    void Function(String)? onChanged,
    void Function(String)? onSubmitted,
    FocusNode? focus,
    TextInputAction? action,
    bool decimal = true,
  }) =>
      TextField(
        controller: c,
        focusNode: focus,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: action,
        textAlign: TextAlign.center,
        keyboardType: decimal
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.number,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
        ),
      );

  Widget _timeBtn(String label, TimeOfDay? t, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            decoration: BoxDecoration(
              color: t == null ? AppColors.bgPage : AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                  color: t == null ? AppColors.border : AppColors.primary),
            ),
            child: Column(children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text(t == null ? 'Tap to set' : clock12(clockToStr(t)),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: t == null ? AppColors.textMuted : AppColors.primary)),
            ]),
          ),
        ),
      );

  Future<void> _pickTime(bool start) async {
    final t = await showTimePicker(
      context: context,
      initialTime: (start ? _startT : _closeT) ?? TimeOfDay.now(),
    );
    if (t == null) return;
    setState(() {
      if (start) {
        _startT = t;
      } else {
        _closeT = t;
      }
    });
  }

  Widget _slipTile(_SLine l) {
    final n = l.slips.length + l.savedSlipIds.length;
    return InkWell(
      onTap: () => _addSlipPhoto(l),
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Weight slip (optional)',
          prefixIcon: n > 0
              ? const Icon(Icons.check_circle, color: AppColors.primary)
              : const Icon(Icons.photo_camera_outlined),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        ),
        child: Text(n > 0 ? '$n photo(s)' : 'Add photo',
            style: TextStyle(color: n > 0 ? AppColors.primary : AppColors.textMuted)),
      ),
    );
  }

  /// The weighing table: one line per weighing, like the bill book.
  Widget _weighTable(_SLine l) {
    if (l.rows.isEmpty) {
      l.rows.add(_WRow()..boxes.text = '5');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Type the weight of each weighing. Boxes are filled in for you.',
          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
      const SizedBox(height: 8),
      Row(children: const [
        SizedBox(width: 26),
        Expanded(
            flex: 2,
            child: Center(
                child: Text('Box',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)))),
        SizedBox(width: 8),
        Expanded(
            flex: 4,
            child: Center(
                child: Text('Load wt (kg)',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)))),
        SizedBox(width: 36),
      ]),
      const SizedBox(height: 4),
      for (var i = 0; i < l.rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(
              width: 26,
              child: Text('${i + 1}',
                  style: const TextStyle(color: AppColors.textMuted)),
            ),
            Expanded(
              flex: 2,
              child: _bigNum(l.rows[i].boxes,
                  decimal: false, onChanged: (_) => _recalcRows(l)),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: _bigNum(
                l.rows[i].kg,
                hint: 'weight',
                focus: l.rows[i].kgFocus,
                action: TextInputAction.next,
                onChanged: (_) => _recalcRows(l),
                onSubmitted: (_) {
                  if (i == l.rows.length - 1 && l.rows[i].w > 0) _addRow(l);
                },
              ),
            ),
            SizedBox(
              width: 36,
              child: l.rows.length > 1
                  ? IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded,
                          color: AppColors.danger, size: 20),
                      onPressed: () {
                        final removed = l.rows.removeAt(i);
                        _recalcRows(l);
                        WidgetsBinding.instance
                            .addPostFrameCallback((_) => removed.dispose());
                      },
                    )
                  : null,
            ),
          ]),
        ),
      OutlinedButton.icon(
        onPressed: () => _addRow(l),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add line'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(46),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
      ),
      const SizedBox(height: 12),
      _billTotals(l),
    ]);
  }

  /// Totals exactly as on the paper bill. Only "No. of birds" is typed.
  Widget _billTotals(_SLine l) {
    final total = l.v(l.load);
    final boxes = l.v(l.box);
    final empty = l.v(l.empty);
    final net = l.v(l.kg);
    final birds = l.v(l.birds);
    final avg = birds > 0 && net > 0 ? net / birds : 0.0;
    Widget row(String k, String v, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(
              child: Text(k,
                  style: TextStyle(
                      fontSize: strong ? 15 : 13.5,
                      fontWeight: strong ? FontWeight.w800 : FontWeight.w500)),
            ),
            Text(v,
                style: TextStyle(
                    fontSize: strong ? 18 : 14.5,
                    fontWeight: FontWeight.w800,
                    color: strong ? AppColors.primary : null)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgPage,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(children: [
        row('Total boxes', boxes > 0 ? _qty(boxes) : '—'),
        row('Total weight', total > 0 ? '${_qty(total)} kg' : '—'),
        Row(children: [
          const Expanded(
              child: Text('Empty box weight (1 box)', style: TextStyle(fontSize: 13.5))),
          SizedBox(
            width: 92,
            child: TextField(
              controller: l.boxWeight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              onChanged: (_) => _recalcRows(l),
              decoration: const InputDecoration(isDense: true, suffixText: 'kg'),
            ),
          ),
        ]),
        row('Empty (boxes × box weight)', empty > 0 ? '${_qty(empty)} kg' : '—'),
        const Divider(),
        row('Birds weight', net > 0 ? '${_qty(net)} kg' : '—', strong: true),
        const SizedBox(height: 8),
        _bigNum(l.birds,
            label: 'No. of birds',
            decimal: false,
            onChanged: (_) => setState(() {})),
        row('Average weight', avg > 0 ? '${avg.toStringAsFixed(3)} kg' : '—'),
      ]),
    );
  }

  /// The bill for the entry being saved (shown right after sending to the accountant).
  SaleBillData _billData(List<_SLine> valid) => SaleBillData(
        dcNo: _dcNo.text.trim().isNotEmpty ? _dcNo.text.trim() : _billNo.text.trim(),
        date: _iso(_date),
        customer: _customer,
        vehicle: _vehicle.text.trim(),
        driver: widget.driverName,
        startTime: clockToStr(_startT),
        closeTime: clockToStr(_closeT),
        cashPaid: _advanceAmt,
        items: [
          for (final l in valid)
            SaleBillItem(
              itemName: l.item,
              size: l.size,
              lines: l.weighModels,
              totalWeight: l.v(l.load),
              boxes: l.v(l.box),
              emptyWeight: l.v(l.empty),
              netWeight: l.v(l.kg),
              birds: l.v(l.birds),
            ),
        ],
      );

'''

LEGACY_CLOSE = r'''                ]),
                TextButton(
                  onPressed: () => setState(() => l.legacy = false),
                  child: const Text('Enter weights line by line instead'),
                ),
                ] else ...[
                  const SizedBox(height: 10),
                  _weighTable(l),
                  const SizedBox(height: 10),
                  _slipTile(l),
                ],
                if (l.savedSlipIds.isNotEmpty)'''

edit(S, [
# imports
("import 'driver_purchase_screen.dart' show pickFromList, SuggestText;\n",
 "import 'driver_purchase_screen.dart' show pickFromList, SuggestText;\nimport 'driver_purchase_view.dart' show parseClock, clockToStr, clock12;\nimport 'driver_sale_bill_page.dart';\nimport '../../services/sale_bill_service.dart';\n", 1),
# _SLine + _WRow
("  final box = TextEditingController();\n  final List<Uint8List> slips = [];\n",
 "  final box = TextEditingController();\n  final List<_WRow> rows = []; // one per weighing line on the bill\n  final boxWeight = TextEditingController(text: '6.78'); // empty weight of ONE box\n  bool legacy = false; // old entry that only has totals\n  final List<Uint8List> slips = [];\n", 1),
("    box.dispose();\n  }\n}\n\nclass DriverSaleFormPage extends StatefulWidget {\n",
 r'''    box.dispose();
    boxWeight.dispose();
    for (final r in rows) {
      r.dispose();
    }
  }

  bool get hasRows => rows.any((r) => r.kg.text.trim().isNotEmpty);

  List<SaleWeigh> get weighModels => [
        for (final r in rows)
          if (r.w > 0) SaleWeigh(boxes: r.b, kg: r.w),
      ];
}

/// One line of the weighing table: [boxes] and their [kg].
class _WRow {
  final boxes = TextEditingController();
  final kg = TextEditingController();
  final kgFocus = FocusNode();
  double get b => double.tryParse(boxes.text.trim()) ?? 0;
  double get w => double.tryParse(kg.text.trim()) ?? 0;

  void dispose() {
    boxes.dispose();
    kg.dispose();
    kgFocus.dispose();
  }
}

class DriverSaleFormPage extends StatefulWidget {
''', 1),
# state fields
("  String _advanceMode = 'Cash';\n  final List<_SLine> _lines = [_SLine()];\n",
 "  String _advanceMode = 'Cash';\n  TimeOfDay? _startT;\n  TimeOfDay? _closeT;\n  final List<_SLine> _lines = [_SLine()];\n", 1),
# edit mode load
("    _notes.text = x.notes;\n    _advance.text = _blank0(x.advanceAmount);\n",
 "    _notes.text = x.notes;\n    _startT = parseClock(x.startTime);\n    _closeT = parseClock(x.closeTime);\n    _advance.text = _blank0(x.advanceAmount);\n", 1),
("            ..box.text = _blank0(it.noOfTare)\n            ..savedSlipIds.addAll(it.slipIds),\n",
 r'''            ..box.text = _blank0(it.noOfTare)
            ..legacy = it.weighs.isEmpty &&
                (it.kg > 0 || it.noOfTare > 0 || it.loadWeight > 0)
            ..boxWeight.text = it.boxWeight > 0 ? _qty(it.boxWeight) : '6.78'
            ..rows.addAll([
              for (final w in it.weighs)
                _WRow()
                  ..boxes.text = _blank0(w.boxes)
                  ..kg.text = _blank0(w.kg),
            ])
            ..savedSlipIds.addAll(it.slipIds),
''', 1),
# helpers
("  Widget _lineCard(int i) {\n", HELPERS + "  Widget _lineCard(int i) {\n", 1),
# line card: new table, old fields only for old entries
("                const SizedBox(height: 10),\n                Row(children: [\n                  Expanded(\n                      child: _num(l.load, 'Load wt (kg)',",
 "                if (l.legacy && !l.hasRows) ...[\n                const SizedBox(height: 10),\n                Row(children: [\n                  Expanded(\n                      child: _num(l.load, 'Load wt (kg)',", 1),
("                ]),\n                if (l.savedSlipIds.isNotEmpty)", LEGACY_CLOSE, 1),
# start / closing time in delivery details
("                icon: Icons.directions_car_outlined,\n              ),\n            ],\n          ),\n          SectionLabel(\n            'Items',",
 r'''                icon: Icons.directions_car_outlined,
              ),
              const SizedBox(height: 10),
              Row(children: [
                _timeBtn('Starting time', _startT, () => _pickTime(true)),
                const SizedBox(width: 10),
                _timeBtn('Closing time', _closeT, () => _pickTime(false)),
              ]),
            ],
          ),
          SectionLabel(
            'Items',''', 1),
# save: body
("      'dcNo': _dcNo.text.trim(),\n      'vehicleNo': _vehicle.text.trim(),\n",
 "      'dcNo': _dcNo.text.trim(),\n      'vehicleNo': _vehicle.text.trim(),\n      'startTime': clockToStr(_startT),\n      'closeTime': clockToStr(_closeT),\n", 1),
("noOfTare: l.v(l.box),\n", "noOfTare: l.v(l.box),\n            weighs: l.weighModels,\n            boxWeight: l.v(l.boxWeight),\n", 2),
# after saving -> show the bill
("      Navigator.of(context).pop(true);\n    } catch (e) {\n      if (!mounted) return;\n      setState(() => _saving = false);\n      _toast(_err(e, 'Could not submit entry'));",
 r'''      final bill = _billData(valid);
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => DriverSaleBillPage(data: bill, justSaved: true)),
        result: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_err(e, 'Could not submit entry'));''', 1),
# offline: bill is made on the phone, so show it here too
("          await OfflineQueue.enqueue(kind: 'sale', body: body, itemSlips: allItemSlips);\n          if (!mounted) return;\n          _toast('No network: saved on this phone. It will be sent automatically.');\n          Navigator.of(context).pop(true);\n          return;",
 r'''          await OfflineQueue.enqueue(kind: 'sale', body: body, itemSlips: allItemSlips);
          if (!mounted) return;
          _toast('No network: saved on this phone. It will be sent automatically.');
          final offlineBill = _billData(valid);
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
                builder: (_) => DriverSaleBillPage(data: offlineBill, justSaved: true)),
            result: true,
          );
          return;''', 1),
# list tile: Bill button
("                const Spacer(),\n                if (e.isPending) ...[\n                  IconButton(\n                    tooltip: 'Edit',",
 r'''                const Spacer(),
                if (!e.isPayment)
                  IconButton(
                    tooltip: 'Bill / send on WhatsApp',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.receipt_long_outlined,
                        size: 20, color: AppColors.primary),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) =>
                            DriverSaleBillPage(data: SaleBillData.fromDraft(e)))),
                  ),
                if (e.isPending) ...[
                  IconButton(
                    tooltip: 'Edit',''', 1),
])
print('\n'.join(failed) if failed else 'ALL EDITS APPLIED')
