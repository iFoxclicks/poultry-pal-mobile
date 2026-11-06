import os, sys
ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
FL = os.path.join(ROOT, 'lib') + os.sep
failed = []

def load(path):
    raw = open(path, 'rb').read().decode('utf-8')
    return raw, ('\r\n' in raw), raw.replace('\r\n', '\n')

def save(path, t, crlf):
    if crlf: t = t.replace('\n', '\r\n')
    open(path, 'wb').write(t.encode('utf-8'))

def edit(path, pairs):
    raw, crlf, t = load(path)
    for i, (old, new, cnt) in enumerate(pairs):
        n = t.count(old)
        if n != cnt:
            failed.append(f'{os.path.basename(path)} edit #{i}: expected {cnt} match, found {n}: {old[:70]!r}')
            continue
        t = t.replace(old, new)
    save(path, t, crlf)

# ───────────────────────── MODEL ─────────────────────────
edit(FL + 'models/driver_purchase_models.dart', [
("class DriverOptions {\n",
"""/// Supervisor + branch last used for a farm (auto-filled when the farm is picked).
class FarmInfo {
  final String supervisor;
  final String branch;
  const FarmInfo(this.supervisor, this.branch);
}

class DriverOptions {
""", 1),
("  final Map<String, FarmKm> lastKmByFarm;\n",
 "  final Map<String, FarmKm> lastKmByFarm;\n  final Map<String, FarmInfo> farmInfo; // key = lower-cased farm name\n  final Map<String, String> defaults; // this driver's last vendor / item / size / vehicle\n", 1),
("    this.lastKmByFarm = const {},\n",
 "    this.lastKmByFarm = const {},\n    this.farmInfo = const {},\n    this.defaults = const {},\n", 1),
("          : const {},\n    );\n  }\n}\n\nclass DriverPurchaseList",
"""          : const {},
      farmInfo: j['farmInfo'] is Map
          ? {
              for (final e in (j['farmInfo'] as Map).entries)
                if (e.value is Map)
                  e.key.toString(): FarmInfo(
                    asString((e.value as Map)['supervisor']),
                    asString((e.value as Map)['branch']),
                  ),
            }
          : const {},
      defaults: j['defaults'] is Map
          ? {
              for (final e in (j['defaults'] as Map).entries)
                e.key.toString(): asString(e.value),
            }
          : const {},
    );
  }
}

class DriverPurchaseList""", 1),
])

# ───────────────────────── SCREEN: small edits ─────────────────────────
S = FL + 'screens/driver/driver_purchase_screen.dart'
edit(S, [
# state fields
("  TimeOfDay? _farmIn;\n", "  final _moreCtl = ExpansionTileController();\n  TimeOfDay? _farmIn;\n", 1),
("  String _autoFarmTo = '';\n", "  String _autoFarmTo = '';\n  String _autoSup = '';\n  String _autoBranch = '';\n", 1),
# farm -> supervisor + branch autofill
("        _lastFarmKey = key;\n        final km = widget.options.lastKmByFarm[key];\n",
"""        _lastFarmKey = key;
        final fi = widget.options.farmInfo[key];
        if (fi != null) {
          if (fi.supervisor.isNotEmpty &&
              (_supervisor.text.trim().isEmpty || _supervisor.text == _autoSup)) {
            _autoSup = fi.supervisor;
            _supervisor.text = fi.supervisor;
          }
          if (fi.branch.isNotEmpty &&
              (_branch.text.trim().isEmpty || _branch.text == _autoBranch)) {
            _autoBranch = fi.branch;
            _branch.text = fi.branch;
          }
        }
        final km = widget.options.lastKmByFarm[key];
""", 1),
# defaults for a NEW entry (vendor / vehicle / item / size from this driver's last entry)
("      return;\n    }\n    _date = DateTime.tryParse(x.date) ?? parseAppDate(x.date) ?? DateTime.now();",
"""      final df = widget.options.defaults;
      _vendor = df['vendor'] ??
          (widget.options.vendors.length == 1 ? widget.options.vendors.first : '');
      _vehicle.text = df['vehicle'] ?? '';
      _lines.first.item = df['item'] ?? '';
      _lines.first.size = df['size'] ?? '';
      return;
    }
    _date = DateTime.tryParse(x.date) ?? parseAppDate(x.date) ?? DateTime.now();""", 1),
# _bigNum: optional decimal keypad
("{void Function(String)? onChanged}) =>\n      TextField(\n        controller: c,\n        onChanged: onChanged,\n        textAlign: TextAlign.center,\n        keyboardType: TextInputType.number,",
 "{void Function(String)? onChanged, bool decimal = false}) =>\n      TextField(\n        controller: c,\n        onChanged: onChanged,\n        textAlign: TextAlign.center,\n        keyboardType: decimal\n            ? const TextInputType.numberWithOptions(decimal: true)\n            : TextInputType.number,", 1),
# _setsBlock: optional header
("  Widget _setsBlock(_DLine l) {\n", "  Widget _setsBlock(_DLine l, {bool header = true}) {\n", 1),
("""          const Text('Boxes & birds  ·  பெட்டி & கோழி',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          const Text(
              'Same birds in every box? Fill one line.\\nDifferent counts? Add another line.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 10),
""",
"""          if (header) ...[
            const Text('Boxes & birds  ·  பெட்டி & கோழி',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
          ],
          const Text(
              'Same birds in every box? Fill one line.\\nDifferent counts? Add another line.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 10),
""", 1),
# validation
("    if (_vendor.isEmpty) return _toast('Select the vendor');\n",
"""    if (_farm.text.trim().isEmpty) return _toast('Select the farm');
    if (_vendor.isEmpty) {
      _moreCtl.expand();
      return _toast('Select the vendor (in More details)');
    }
""", 1),
("_toast('Add at least one item')", "_toast('Select the item')", 1),
])

# ───────────────────────── SCREEN: new helpers ─────────────────────────
HELPERS = r'''  // ── Easy-mode helpers (numbered steps) ───────────────────────────
  _DLine get _main => _lines.first;

  Widget _stepCard({
    required int n,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: AppColors.primary, shape: BoxShape.circle),
              child: Text('$n',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ]),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _itemRow(_DLine l) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _pickerField(
          label: 'Item',
          value: l.item.isEmpty ? 'Select item' : l.item,
          onTap: () => _pickItem(l),
          icon: Icons.inventory_2_outlined,
          placeholder: l.item.isEmpty,
        ),
      );

  /// Total weight + empty weight -> big Net weight (and average) shown automatically.
  Widget _weightBlock(_DLine l) {
    final net = l._v(l.kg);
    final birds = l._v(l.birds);
    final avg = birds > 0 && net > 0 ? net / birds : 0.0;
    final tooHigh = l._v(l.load) > 0 && l._v(l.empty) > l._v(l.load);
    return Column(children: [
      Row(children: [
        Expanded(
            child: _bigNum(l.load, 'Total weight (kg)',
                decimal: true, onChanged: (_) => _recalcKg(l))),
        const SizedBox(width: 10),
        Expanded(
            child: _bigNum(l.empty, 'Empty weight (kg)',
                decimal: true, onChanged: (_) => _recalcKg(l))),
      ]),
      const SizedBox(height: 10),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(children: [
          const Text('Net weight  ·  நிகர எடை',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(net > 0 ? '${_qty(net)} kg' : '—',
              style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary)),
          if (avg > 0)
            Text('Average ${avg.toStringAsFixed(3)} kg per bird',
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.textSecondary)),
        ]),
      ),
      if (tooHigh)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('Empty weight is more than total weight - please check',
              style: TextStyle(fontSize: 12, color: AppColors.danger)),
        ),
    ]);
  }

  /// One big camera button for the farm slip (+ thumbnails of photos already added).
  Widget _slipBlock(_DLine l) {
    final count = l.slips.length + l.savedSlipIds.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        onTap: () => _addSlipPhoto(l),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            color: count > 0 ? AppColors.primaryLight : AppColors.bgPage,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
                color: count > 0 ? AppColors.primary : AppColors.border),
          ),
          child: Column(children: [
            Icon(count > 0 ? Icons.check_circle_rounded : Icons.photo_camera_rounded,
                size: 36,
                color: count > 0 ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(height: 6),
            Text(
                count > 0
                    ? '$count photo(s) added - tap to add more'
                    : 'Take a photo of the farm slip',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
      if (l.slips.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (var s = 0; s < l.slips.length; s++)
              Stack(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(l.slips[s], width: 72, height: 72, fit: BoxFit.cover),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: GestureDetector(
                    onTap: () => setState(() => l.slips.removeAt(s)),
                    child: const CircleAvatar(
                        radius: 10,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.close, size: 12, color: Colors.white)),
                  ),
                ),
              ]),
          ]),
        ),
    ]);
  }

'''
edit(S, [("  Widget _lineCard(int i) {\n", HELPERS + "  Widget _lineCard(int i) {\n", 1)])

# ───────────────────────── SCREEN: new body (replace ListView) ─────────────────────────
NEWBODY = r'''      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // 1 ─ Farm (supervisor & branch fill in by themselves)
          _stepCard(n: 1, title: 'Farm  ·  பண்ணை', children: [
            SuggestText(
              label: 'Farm',
              controller: _farm,
              options: widget.options.farms,
              icon: Icons.agriculture_outlined,
            ),
            const SizedBox(height: 10),
            SuggestText(
              label: 'Supervisor',
              controller: _supervisor,
              options: widget.options.supervisors,
              icon: Icons.badge_outlined,
            ),
            const SizedBox(height: 10),
            SuggestText(
              label: 'Branch',
              controller: _branch,
              options: widget.options.branches,
              icon: Icons.account_balance_outlined,
            ),
          ]),

          // 2 ─ Boxes & birds
          _stepCard(n: 2, title: 'Boxes & birds  ·  பெட்டி & கோழி', children: [
            _itemRow(_main),
            _setsBlock(_main, header: false),
            const SizedBox(height: 10),
            _lineSummary(_main),
          ]),

          // 3 ─ Weight
          _stepCard(n: 3, title: 'Weight  ·  எடை', children: [_weightBlock(_main)]),

          // 4 ─ Farm time
          _stepCard(n: 4, title: 'Farm time  ·  பண்ணை நேரம்', children: [
            Row(children: [
              _timeBtn('Reached farm\n(farm in)', _farmIn, () => _pickTime(true)),
              const SizedBox(width: 10),
              _timeBtn('Left farm\n(farm out)', _farmOut, () => _pickTime(false)),
            ]),
          ]),

          // 5 ─ Photo of the slip
          _stepCard(n: 5, title: 'Photo of slip  ·  சீட்டு படம்', children: [
            _slipBlock(_main),
          ]),

          // Everything else is optional or already filled in -> hidden until needed
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              boxShadow: AppShadow.card,
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                controller: _moreCtl,
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                title: const Text('More details (optional)  ·  மேலும்',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                subtitle: const Text(
                    'Vendor, vehicle, date, km, cash paid, expenses, notes',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                children: [
                  _pickerField(
                    label: 'Date',
                    value: _show(_iso(_date)),
                    onTap: _pickDate,
                    icon: Icons.calendar_today_outlined,
                  ),
                  const SizedBox(height: 10),
                  _pickerField(
                    label: 'Vendor',
                    value: _vendor.isEmpty ? 'Select vendor' : _vendor,
                    onTap: _pickVendor,
                    icon: Icons.store_outlined,
                    placeholder: _vendor.isEmpty,
                  ),
                  const SizedBox(height: 10),
                  SuggestText(
                    label: 'Vehicle no.',
                    controller: _vehicle,
                    options: widget.options.vehicles,
                    icon: Icons.local_shipping_outlined,
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _num(_fromKm, 'From km', icon: Icons.arrow_upward_rounded)),
                    const SizedBox(width: 10),
                    Expanded(child: _num(_toKm, 'To km', icon: Icons.arrow_downward_rounded)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: HeroMode(
                        enabled: false,
                        child: OdometerPhotoTile(
                          label: 'Start odometer photo',
                          hasSaved: (widget.existing?.odoStartId ?? '').isNotEmpty,
                          savedId: widget.existing?.odoStartId ?? '',
                          onChanged: (b) => _odoStart = b,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: HeroMode(
                        enabled: false,
                        child: OdometerPhotoTile(
                          label: 'End odometer photo',
                          hasSaved: (widget.existing?.odoEndId ?? '').isNotEmpty,
                          savedId: widget.existing?.odoEndId ?? '',
                          onChanged: (b) => _odoEnd = b,
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  _num(_paidFarm, 'Cash paid at the farm (₹)',
                      icon: Icons.payments_outlined),
                  const SizedBox(height: 10),
                  _expenseSection(),
                  TextField(
                    controller: _notes,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  for (var i = 1; i < _lines.length; i++) ...[
                    const SizedBox(height: 10),
                    _lineCard(i),
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _lines.add(_DLine())),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add another item'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
'''
raw, crlf, t = load(S)
a = t.find("      body: ListView(\n        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),\n        children: [\n")
b = t.find("      bottomNavigationBar: SafeArea(", a)
if a < 0 or b < 0:
    failed.append('could not find the ListView body / bottomNavigationBar anchors in build()')
else:
    t = t[:a] + NEWBODY + t[b:]
    save(S, t, crlf)

print('\n'.join(failed) if failed else 'ALL EDITS APPLIED')
