import os, sys
ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
P = os.path.join(ROOT, 'lib', 'screens', 'driver', 'driver_purchase_screen.dart')
raw = open(P, 'rb').read().decode('utf-8')
crlf = '\r\n' in raw
t = raw.replace('\r\n', '\n')
problems = []

OLD_BODY = r'''      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.amberLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.info_outline_rounded, size: 18, color: AppColors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'This goes to the wholesale accountant first. It is added to purchases only after they verify it.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.amber),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          _sectionCard(
            title: 'Trip details',
            icon: Icons.local_shipping_outlined,
            children: [
              _pickerField(
                label: 'Date',
                value: _show(_iso(_date)),
                onTap: _pickDate,
                icon: Icons.calendar_today_rounded,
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
              TextField(
                controller: _billNo,
                readOnly: true,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Bill no',
                  prefixIcon: Icon(Icons.receipt_long_outlined),
                ),
              ),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Driver',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                child: Text(widget.driverName),
              ),
              const SizedBox(height: 10),
              SuggestText(
                label: 'Vehicle no.',
                controller: _vehicle,
                options: widget.options.vehicles,
                icon: Icons.directions_car_outlined,
              ),
            ],
          ),

          _sectionCard(
            title: 'Farm time  ·  பண்ணை நேரம்',
            icon: Icons.schedule_rounded,
            children: [
              Row(children: [
                _timeBtn('Reached farm\n(farm in)', _farmIn, () => _pickTime(true)),
                const SizedBox(width: 10),
                _timeBtn('Left farm\n(farm out)', _farmOut, () => _pickTime(false)),
              ]),
            ],
          ),

          _sectionCard(
            title: 'Farm & route',
            icon: Icons.place_outlined,
            children: [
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
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: _num(_fromKm, 'From km',
                        icon: Icons.arrow_upward_rounded)),
                const SizedBox(width: 10),
                Expanded(
                    child: _num(_toKm, 'To km',
                        icon: Icons.arrow_downward_rounded)),
              ]),
              const SizedBox(height: 10),

              Row(
                children: [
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
                ],
              ),
            ],
          ),

          _sectionCard(
            title: 'Cash paid to farm',
            icon: Icons.currency_rupee_rounded,
            children: [
              _num(_paidFarm, 'Cash paid at the farm (₹)',
                  icon: Icons.payments_outlined),
            ],
          ),

          SectionLabel(
            'Items',
            trailing: (totalKg > 0 || totalBirds > 0)
                ? Text(
                    '${_qty(totalKg)} kg · ${_qty(totalBirds)} birds',
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary),
                  )
                : null,
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          OutlinedButton.icon(
            onPressed: () => setState(() => _lines.add(_DLine())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add item'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
            ),
          ),
          const SizedBox(height: 16),

          _expenseSection(),

          _sectionCard(
            title: 'Notes',
            icon: Icons.notes_rounded,
            children: [
              TextField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Optional remarks for the accountant…',
                ),
              ),
            ],
          ),
        ],
      ),

'''

# 1) put the original page layout back (date, vendor, bill no first ... items last)
a = t.find("      body: ListView(\n        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),\n        children: [\n")
b = t.find("      bottomNavigationBar: SafeArea(", a)
if a < 0 or b < 0:
    problems.append('could not find the page body (ListView ... bottomNavigationBar)')
else:
    t = t[:a] + OLD_BODY + t[b:]

# 2) remove the 5-step helper widgets
a = t.find("  // ── Easy-mode helpers (numbered steps)")
b = t.find("  Widget _lineCard(int i) {\n", a)
if a < 0 or b < 0:
    problems.append('could not find the 5-step helper block')
else:
    t = t[:a] + t[b:]

def rep(old, new, name):
    global t
    n = t.count(old)
    if n != 1:
        problems.append(f'{name}: expected 1 match, found {n}')
    else:
        t = t.replace(old, new)

# 3) undo the extra validation / defaults that belonged to the 5-step form
rep("""    if (_farm.text.trim().isEmpty) return _toast('Select the farm');
    if (_vendor.isEmpty) {
      _moreCtl.expand();
      return _toast('Select the vendor (in More details)');
    }
""", "    if (_vendor.isEmpty) return _toast('Select the vendor');\n", 'vendor validation')
rep("_toast('Select the item')", "_toast('Add at least one item')", 'item toast')
rep("""      final df = widget.options.defaults;
      _vendor = df['vendor'] ??
          (widget.options.vendors.length == 1 ? widget.options.vendors.first : '');
      _vehicle.text = df['vehicle'] ?? '';
      _lines.first.item = df['item'] ?? '';
      _lines.first.size = df['size'] ?? '';
      return;""", "      return;", 'defaults block')
rep("  final _moreCtl = ExpansionTileController();\n", "", '_moreCtl')

open(P, 'wb').write((t.replace('\n', '\r\n') if crlf else t).encode('utf-8'))
print('\n'.join(problems) if problems else 'DONE - old layout restored, farm -> supervisor/branch auto-fill kept')
