import sys, os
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
    if crlf: t = t.replace('\n', '\r\n')
    open(path, 'wb').write(t.encode('utf-8'))
# ---------- MODEL ----------
edit(FL+'models/driver_purchase_models.dart',[
("class DriverDraftItem {\n",
"""/// One "set" of boxes that all hold the same number of birds (e.g. 122 boxes x 9 birds).
class BoxSet {
  final double boxes;
  final double perBox;
  const BoxSet({this.boxes = 0, this.perBox = 0});

  double get birds => boxes * perBox;

  factory BoxSet.fromJson(Map<String, dynamic> j) =>
      BoxSet(boxes: asDouble(j['boxes']), perBox: asDouble(j['perBox']));

  Map<String, dynamic> toJson() => {'boxes': boxes, 'perBox': perBox};
}

class DriverDraftItem {
""",1),
("  final List<String> slipIds; // Weight slip IDs for this item\n",
 "  final List<String> slipIds; // Weight slip IDs for this item\n  final List<BoxSet> sets; // boxes x birds-per-box lines\n",1),
("    this.noOfTare = 0,\n    this.slipIds = const [],\n",
 "    this.noOfTare = 0,\n    this.slipIds = const [],\n    this.sets = const [],\n",1),
("        noOfTare: asDouble(j['noOfTare']),\n        slipIds:",
 "        noOfTare: asDouble(j['noOfTare']),\n        sets: j['sets'] is List\n            ? (j['sets'] as List)\n                .whereType<Map<String, dynamic>>()\n                .map(BoxSet.fromJson)\n                .toList()\n            : const [],\n        slipIds:",1),
("        if (noOfTare > 0) 'noOfTare': noOfTare,\n",
 "        if (noOfTare > 0) 'noOfTare': noOfTare,\n        if (sets.isNotEmpty) 'sets': sets.map((s) => s.toJson()).toList(),\n",1),
("  final String supervisor;\n", "  final String supervisor;\n  final String farmTimeIn; // \"HH:mm\"\n  final String farmTimeOut; // \"HH:mm\"\n",1),
("    this.supervisor = '',\n", "    this.supervisor = '',\n    this.farmTimeIn = '',\n    this.farmTimeOut = '',\n",1),
("      supervisor: asString(j['supervisor']),\n", "      supervisor: asString(j['supervisor']),\n      farmTimeIn: asString(j['farmTimeIn']),\n      farmTimeOut: asString(j['farmTimeOut']),\n",1),
])

# ---------- FORM / LIST SCREEN ----------
edit(FL+'screens/driver/driver_purchase_screen.dart',[
("import '../auth/login_screen.dart';\n","import '../auth/login_screen.dart';\nimport 'driver_purchase_view.dart';\n",1),
# tap a tile -> view page
("    final itemNames = e.items.map((i) => i.itemName).toSet().join(', ');\n    return Container(\n",
 "    final itemNames = e.items.map((i) => i.itemName).toSet().join(', ');\n    return GestureDetector(\n      behavior: HitTestBehavior.opaque,\n      onTap: () => Navigator.of(context).push(\n          MaterialPageRoute(builder: (_) => DriverPurchaseViewPage(draft: e))),\n      child: Container(\n",1),
("            _rejectBanner(e.rejectReason),\n        ],\n      ),\n    );\n  }\n",
 "            _rejectBanner(e.rejectReason),\n        ],\n      ),\n      ),\n    );\n  }\n",1),
# _DLine + _SetRow
("  final box = TextEditingController();\n  final List<Uint8List> slips = [];\n",
 "  final box = TextEditingController();\n  final List<_SetRow> sets = []; // boxes x birds-per-box lines\n  bool legacy = false; // old entry that only has totals\n  final List<Uint8List> slips = [];\n",1),
("    box.dispose();\n  }\n}\n\nclass _XRow {\n",
 """    box.dispose();
    for (final s in sets) {
      s.dispose();
    }
  }

  bool get hasSets => sets.any(
      (s) => s.boxes.text.trim().isNotEmpty || s.perBox.text.trim().isNotEmpty);

  List<BoxSet> get setModels => [
        for (final s in sets)
          if (s.b > 0 && s.p > 0) BoxSet(boxes: s.b, perBox: s.p),
      ];
}

/// One line: [boxes] x [birds in each box] = birds
class _SetRow {
  final boxes = TextEditingController();
  final perBox = TextEditingController();
  double get b => double.tryParse(boxes.text.trim()) ?? 0;
  double get p => double.tryParse(perBox.text.trim()) ?? 0;
  double get birds => b * p;

  void dispose() {
    boxes.dispose();
    perBox.dispose();
  }
}

class _XRow {
""",1),
# state fields
("  final _paidFarm = TextEditingController();\n  final List<_DLine> _lines = [_DLine()];\n",
 "  final _paidFarm = TextEditingController();\n  TimeOfDay? _farmIn;\n  TimeOfDay? _farmOut;\n  final List<_DLine> _lines = [_DLine()];\n",1),
# edit-mode load
("    _paidFarm.text = _blank0(x.paidToFarm);\n",
 "    _paidFarm.text = _blank0(x.paidToFarm);\n    _farmIn = parseClock(x.farmTimeIn);\n    _farmOut = parseClock(x.farmTimeOut);\n",1),
("            ..box.text = _blank0(it.noOfTare)\n            ..savedSlipIds.addAll(it.slipIds),\n",
 """            ..box.text = _blank0(it.noOfTare)
            ..legacy = it.sets.isEmpty && (it.noOfTare > 0 || it.birds > 0)
            ..sets.addAll([
              for (final s in it.sets)
                _SetRow()
                  ..boxes.text = _blank0(s.boxes)
                  ..perBox.text = _blank0(s.perBox),
            ])
            ..savedSlipIds.addAll(it.slipIds),
""",1),
# helpers in state (before _addSlipPhoto)
("  Future<void> _addSlipPhoto(_DLine l) async {\n",
 """  /// Boxes x birds-per-box lines -> total boxes + total birds.
  void _recalcSets(_DLine l) {
    if (!l.hasSets) {
      if (!l.legacy) {
        l.box.clear();
        l.birds.clear();
      }
      setState(() {});
      return;
    }
    final boxes = l.sets.fold(0.0, (s, r) => s + r.b);
    final birds = l.sets.fold(0.0, (s, r) => s + r.birds);
    l.box.text = _blank0(boxes);
    l.birds.text = _blank0(birds);
    setState(() {});
  }

  Future<void> _pickTime(bool isIn) async {
    final t = await showTimePicker(
      context: context,
      initialTime: (isIn ? _farmIn : _farmOut) ?? TimeOfDay.now(),
    );
    if (t == null) return;
    setState(() {
      if (isIn) {
        _farmIn = t;
      } else {
        _farmOut = t;
      }
    });
  }

  Widget _bigNum(TextEditingController c, String label,
          {void Function(String)? onChanged}) =>
      TextField(
        controller: c,
        onChanged: onChanged,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
        ),
      );

  Widget _timeBtn(String label, TimeOfDay? t, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            decoration: BoxDecoration(
              color: t == null ? AppColors.bgPage : AppColors.primaryLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                  color: t == null ? AppColors.border : AppColors.primary),
            ),
            child: Column(children: [
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12.5, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              Text(t == null ? 'Tap to set' : clock12(clockToStr(t)),
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: t == null ? AppColors.textMuted : AppColors.primary)),
            ]),
          ),
        ),
      );

  Widget _setsBlock(_DLine l) {
    if (l.sets.isEmpty) l.sets.add(_SetRow());
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bgPage,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Boxes & birds  ·  பெட்டி & கோழி',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          const Text(
              'Same birds in every box? Fill one line.\\nDifferent counts? Add another line.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 10),
          for (var s = 0; s < l.sets.length; s++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                    child: _bigNum(l.sets[s].boxes, 'Boxes',
                        onChanged: (_) => _recalcSets(l))),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5),
                  child: Text('×',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                Expanded(
                    child: _bigNum(l.sets[s].perBox, 'Birds/box',
                        onChanged: (_) => _recalcSets(l))),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5),
                  child: Text('=',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                SizedBox(
                  width: 52,
                  child: Text(l.sets[s].birds > 0 ? _qty(l.sets[s].birds) : '—',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary)),
                ),
                if (l.sets.length > 1)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    icon: const Icon(Icons.close_rounded,
                        color: AppColors.danger, size: 20),
                    onPressed: () {
                      final removed = l.sets.removeAt(s);
                      _recalcSets(l);
                      WidgetsBinding.instance
                          .addPostFrameCallback((_) => removed.dispose());
                    },
                  ),
              ]),
            ),
          OutlinedButton.icon(
            onPressed: () => setState(() => l.sets.add(_SetRow())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add another line'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineSummary(_DLine l) {
    final boxes = l._v(l.box), birds = l._v(l.birds), kg = l._v(l.kg);
    final avg = birds > 0 && kg > 0 ? kg / birds : 0.0;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      _totalChip(Icons.inventory_2_outlined, '${_qty(boxes)} boxes'),
      _totalChip(Icons.egg_alt_outlined, '${_qty(birds)} birds'),
      if (avg > 0)
        _totalChip(Icons.scale_outlined, 'Avg ${avg.toStringAsFixed(3)} kg'),
    ]);
  }

  Future<void> _addSlipPhoto(_DLine l) async {
""",1),
# line card: sets block before weights
("                const SizedBox(height: 10),\n                Row(children: [\n                  Expanded(\n                      child: _num(l.load, 'Load wt (kg)',",
 "                const SizedBox(height: 10),\n                _setsBlock(l),\n                const SizedBox(height: 10),\n                Row(children: [\n                  Expanded(\n                      child: _num(l.load, 'Load wt (kg)',",1),
# replace old box/birds row
("""                Row(children: [
                  Expanded(
                      child: _num(l.box, 'No. of box',
                          icon: Icons.inventory_2_outlined)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _num(l.birds, 'No. of birds',
                          icon: Icons.egg_alt_outlined)),
                ]),
""",
"""                // Old entries (no box lines) keep the two manual boxes.
                if (l.legacy && !l.hasSets)
                  Row(children: [
                    Expanded(
                        child: _num(l.box, 'No. of box',
                            icon: Icons.inventory_2_outlined)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _num(l.birds, 'No. of birds',
                            icon: Icons.egg_alt_outlined)),
                  ])
                else
                  _lineSummary(l),
""",1),
("'Live weight (kg)'","'Net weight (kg)'",1),
# farm time card
("          _sectionCard(\n            title: 'Farm & route',",
 """          _sectionCard(
            title: 'Farm time  ·  பண்ணை நேரம்',
            icon: Icons.schedule_rounded,
            children: [
              Row(children: [
                _timeBtn('Reached farm\\n(farm in)', _farmIn, () => _pickTime(true)),
                const SizedBox(width: 10),
                _timeBtn('Left farm\\n(farm out)', _farmOut, () => _pickTime(false)),
              ]),
            ],
          ),

          _sectionCard(
            title: 'Farm & route',""",1),
# save: body + items
("      'paidToFarm': double.tryParse(_paidFarm.text.trim()) ?? 0,\n",
 "      'paidToFarm': double.tryParse(_paidFarm.text.trim()) ?? 0,\n      'farmTimeIn': clockToStr(_farmIn),\n      'farmTimeOut': clockToStr(_farmOut),\n",1),
("noOfTare: l._v(l.box),\n","noOfTare: l._v(l.box),\n            sets: l.setModels,\n",2),
])


print('\n'.join(failed) if failed else 'ALL EDITS APPLIED')
