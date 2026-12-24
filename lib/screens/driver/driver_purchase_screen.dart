import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/driver_purchase_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/driver_purchase_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/name_photo.dart';
import '../../widgets/tare_weights_sheet.dart';
import 'dart:typed_data';
import '../../widgets/slip_photos.dart';
import '../../services/driver_slip_service.dart';
import '../../services/offline_queue.dart';
import '../auth/login_screen.dart';
import 'driver_purchase_view.dart';
import 'dead_birds_sheet.dart';

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _show(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _normSize(String s) {
  final u = s.trim().toUpperCase();
  return (u == 'BIG' || u == 'SMALL') ? u : '';
}

String _blank0(double v) => v == 0 ? '' : _qty(v);

String _err(Object e, String fallback) => e is ApiException ? e.message : fallback;

// ── Card helpers (shared visual language across the 3 driver screens) ──
Widget _metaChip(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.textMuted),
        const SizedBox(width: 3),
        Text(text,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
      ],
    );

Widget _softTag(String text, {Color? bg, Color? fg}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg ?? AppColors.bgPage,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: fg ?? AppColors.textSecondary)),
    );

Widget _rejectBanner(String reason) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      decoration: const BoxDecoration(
        color: AppColors.redLight,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(AppRadius.lg),
          bottomRight: Radius.circular(AppRadius.lg),
        ),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.red),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Reason: $reason',
              style: const TextStyle(fontSize: 12.5, color: AppColors.red)),
        ),
      ]),
    );

Widget _leadingBadge(IconData icon) => Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: AppColors.primary),
    );

/// Searchable single-choice bottom sheet.
Future<String?> pickFromList(
    BuildContext context, String title, List<String> options) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      String q = '';
      return StatefulBuilder(builder: (ctx, setS) {
        final list = options
            .where((o) => o.toLowerCase().contains(q.trim().toLowerCase()))
            .toList();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.65,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SearchField(hint: 'Search', onChanged: (v) => setS(() => q = v)),
                ),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('Nothing found'))
                      : ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (_, i) => ListTile(
                            title: Text(list[i]),
                            onTap: () => Navigator.pop(ctx, list[i]),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      });
    },
  );
}

// ──────────────────────────────────────────────────────────────────
// LIST — the driver's own submissions and their verification status
// ──────────────────────────────────────────────────────────────────
class DriverPurchaseScreen extends StatefulWidget {
  const DriverPurchaseScreen({super.key});

  @override
  State<DriverPurchaseScreen> createState() => _DriverPurchaseScreenState();
}

class _DriverPurchaseScreenState extends State<DriverPurchaseScreen> {
  DriverPurchaseList? _data;
  bool _loading = true;
  String? _error;
  String _query = '';
  String _status = 'all';
  DateTime _selectedDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    NamePhotoCache.ensureLoaded();
    _load();
  }

  // ── Date helpers ────────────────────────────────────────────────
  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  bool _sameDay(String raw, DateTime d) {
    final dt = DateTime.tryParse(raw) ?? parseAppDate(raw);
    if (dt == null) return false;
    return dt.year == d.year && dt.month == d.month && dt.day == d.day;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final p = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (p != null) {
      if (mounted) setState(() => _selectedDate = DateTime(p.year, p.month, p.day));
    }
  }

  void _shiftDate(int days) {
    // move by calendar day (DateTime.now() carries a time-of-day, which made
    // "tomorrow" look like it was in the future and blocked the > arrow)
    final next = DateTime(_selectedDate.year, _selectedDate.month,
        _selectedDate.day + days);
    if (next.isBefore(DateTime(2020))) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // ✅ Compare dates only — `next` may still carry a time-of-day.
    final nextDay = DateTime(next.year, next.month, next.day);
    if (nextDay.isAfter(today)) return;
    setState(() => _selectedDate = next);
  }

  // ── Load / auth ─────────────────────────────────────────────────
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await DriverPurchaseService.loadMine();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load your entries'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    final nav = Navigator.of(context);
    await context.read<AuthProvider>().logout();
    nav.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  Future<void> _openForm() async {
    final d = _data;
    if (d == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DriverPurchaseFormPage(
        options: d.options,
        driverName: d.driverName,
        initialDate: _selectedDate,
      ),
    ));
    if (saved == true) _load();
  }

  Future<void> _cancel(DriverDraft e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this entry?'),
        content: Text('${e.vendorName} · ${_qty(e.totalKg)} kg will be withdrawn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel entry', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DriverPurchaseService.cancel(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not cancel'))));
    }
  }

  Future<void> _edit(DriverDraft e) async {
    final d = _data;
    if (d == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DriverPurchaseFormPage(
          options: d.options, driverName: d.driverName, existing: e),
    ));
    if (saved == true) _load();
  }

  Future<void> _delete(DriverDraft e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text('${e.vendorName} · ${_qty(e.totalKg)} kg will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DriverPurchaseService.delete(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not delete'))));
    }
  }

  (String, Color, Color) _pill(DriverDraft e) {
    switch (e.status) {
      case 'verified':
        return (e.resultBillNo.isNotEmpty ? 'Verified · ${e.resultBillNo}' : 'Verified',
            AppColors.primary, AppColors.primaryLight);
      case 'rejected':
        return ('Rejected', AppColors.red, AppColors.redLight);
      case 'cancelled':
        return ('Cancelled', AppColors.textMuted, AppColors.bgPage);
      default:
        return e.isReceived
            ? ('Received · with accountant', AppColors.primary, AppColors.primaryLight)
            : ('Not received yet', AppColors.amber, AppColors.amberLight);
    }
  }

  Future<void> _dead(DriverDraft e) async {
    await showPurchaseDeadSheet(context, e);
    if (mounted) _load();
  }

  Widget _tile(DriverDraft e) {
    final p = _pill(e);
    final itemNames = e.items.map((i) => i.itemName).toSet().join(', ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => DriverPurchaseViewPage(draft: e))),
      child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _leadingBadge(Icons.local_shipping_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.vendorName,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          _metaChip(Icons.calendar_today_rounded, _show(e.date)),
                          _metaChip(Icons.egg_alt_outlined,
                              '${_qty(e.totalBirds)} birds'),
                          if (e.vehicleNo.isNotEmpty)
                            _metaChip(
                                Icons.directions_car_outlined, e.vehicleNo),
                          if (e.billNo.isNotEmpty)
                            _metaChip(
                                Icons.receipt_long_outlined, 'Bill ${e.billNo}'),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text('${_qty(e.totalKg)} kg',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if (itemNames.isNotEmpty || e.totalExpenses > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (itemNames.isNotEmpty) _softTag(itemNames),
                if (e.totalExpenses > 0)
                  _softTag('₹${_qty(e.totalExpenses)} exp',
                      bg: AppColors.amberLight, fg: AppColors.amber),
              ]),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Flexible(child: StatusPill(label: p.$1, fg: p.$2, bg: p.$3)),
                const Spacer(),
                if (!e.isRejected && e.status != 'cancelled')
                  TextButton.icon(
                    onPressed: () => _dead(e),
                    icon: const Icon(Icons.warning_amber_rounded, size: 18),
                    label: Text((e.deadAtFarm + e.deadInTransit) > 0
                        ? 'Dead: ${_qty(e.deadAtFarm + e.deadInTransit)}'
                        : 'Dead birds'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: (e.deadAtFarm + e.deadInTransit) > 0
                          ? AppColors.red
                          : AppColors.textSecondary,
                    ),
                  ),
                if (e.isPending && !e.isReceived) ...[
                  IconButton(
                    tooltip: 'Edit',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined,
                        size: 20, color: AppColors.primary),
                    onPressed: () => _edit(e),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 20, color: AppColors.danger),
                    onPressed: () => _delete(e),
                  ),
                ],
                if (e.isPending && e.isReceived)
                  TextButton(
                    onPressed: () => _cancel(e),
                    child: const Text('Cancel'),
                  ),
              ],
            ),
          ),
          if (e.isRejected && e.rejectReason.isNotEmpty)
            _rejectBanner(e.rejectReason),
        ],
      ),
      ),
    );
  }

  // ── Date selector bar ───────────────────────────────────────────
  Widget _dateBar() {
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous day',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => _shiftDate(-1),
        ),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_rounded, size: 16),
            label: Text(
              _isToday
                  ? 'Today · ${_show(_iso(_selectedDate))}'
                  : _show(_iso(_selectedDate)),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md)),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next day',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: _isToday ? null : () => _shiftDate(1),
        ),
        if (!_isToday)
          IconButton(
            tooltip: 'Jump to today',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.today_rounded),
            onPressed: () => setState(() => _selectedDate = DateTime.now()),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _data?.drafts ?? const <DriverDraft>[];

    final list = all.where((e) {
      if (!_sameDay(e.date, _selectedDate)) return false;
      if (_status != 'all' && e.status != _status) return false;
      if (_query.trim().isEmpty) return true;
      return matchesQuery(
          _query, [e.vendorName, e.billNo, e.vehicleNo, e.farm, e.date, e.status]);
    }).toList();

    Widget body;
    if (_loading && _data == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _data == null) {
      body = RefreshableList(
        onRefresh: _load,
        children: [
          EmptyState(
              icon: Icons.error_outline_rounded,
              message: _error!,
              hint: 'Pull down to try again')
        ],
      );
    } else {
      body = RefreshableList(
        onRefresh: _load,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _dateBar(),
          const SizedBox(height: 8),
          SearchField(
              hint: 'Search vendor, vehicle or date',
              onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _status,
            onChanged: (v) => setState(() => _status = v),
            options: const [
              SegmentOption(value: 'all', label: 'All'),
              SegmentOption(value: 'pending', label: 'Pending'),
              SegmentOption(value: 'verified', label: 'Verified'),
              SegmentOption(value: 'rejected', label: 'Rejected'),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.local_shipping_outlined,
              message: _isToday
                  ? 'No entries yet for today'
                  : 'No entries for ${_show(_iso(_selectedDate))}',
              hint: _isToday
                  ? 'Tap “New entry” after loading at the farm'
                  : 'Change the date above, or tap “New entry”',
            )
          else
            for (final e in list) _tile(e),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('Purchase entries'),
        actions: [
          IconButton(
              tooltip: 'Log out',
              icon: const Icon(Icons.logout_rounded),
              onPressed: _logout),
        ],
      ),
      body: body,
      floatingActionButton: _data == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'new_entry_fab',
              onPressed: _openForm,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New entry'),
            ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// FORM
// ──────────────────────────────────────────────────────────────────
class _DLine {
  String item = '';
  String size = '';
  String unit = 'kg'; // 'kg' | 'piece'
  bool get isPiece => unit == 'piece';
  final birds = TextEditingController();
  final kg = TextEditingController();
  final load = TextEditingController();
  final empty = TextEditingController();
  final box = TextEditingController();
  final List<_SetRow> sets = []; // boxes x birds-per-box lines
  bool legacy = false; // old entry that only has totals
  final List<Uint8List> slips = [];
  final List<String> savedSlipIds = [];

  double _v(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  void dispose() {
    birds.dispose();
    kg.dispose();
    load.dispose();
    empty.dispose();
    box.dispose();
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
  final head = TextEditingController();
  final amount = TextEditingController();

  double get amt => double.tryParse(amount.text.trim()) ?? 0;

  void dispose() {
    head.dispose();
    amount.dispose();
  }
}

class SuggestText extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final List<String> options;
  final IconData? icon;
  const SuggestText({
    required this.label,
    required this.controller,
    required this.options,
    this.icon,
  });

  @override
  State<SuggestText> createState() => _SuggestTextState();
}

class _SuggestTextState extends State<SuggestText> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        final list = q.isEmpty
            ? widget.options
            : widget.options.where((o) => o.toLowerCase().contains(q));
        return list.take(8);
      },
      fieldViewBuilder: (ctx, ctrl, focus, _) => TextField(
        controller: ctrl,
        focusNode: focus,
        decoration: InputDecoration(
          labelText: widget.label,
          prefixIcon: widget.icon != null ? Icon(widget.icon) : null,
        ),
      ),
      optionsViewBuilder: (ctx, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(8),
          color: Colors.white,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: 200, maxWidth: MediaQuery.of(ctx).size.width - 32),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    dense: true,
                    title: Text(o),
                    onTap: () => onSelected(o),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DriverPurchaseFormPage extends StatefulWidget {
  final DriverOptions options;
  final String driverName;
  final DriverDraft? existing;
  final DateTime? initialDate;
  const DriverPurchaseFormPage(
      {super.key,
      required this.options,
      required this.driverName,
      this.existing,
      this.initialDate});

  @override
  State<DriverPurchaseFormPage> createState() => _DriverPurchaseFormPageState();
}

class _DriverPurchaseFormPageState extends State<DriverPurchaseFormPage> {
  DateTime _date = DateTime.now();
  String _vendor = '';
  late final _billNo = TextEditingController(text: widget.options.nextBillNo);
  final _farm = TextEditingController();
  final _supervisor = TextEditingController();
  final _branch = TextEditingController();
  final _vehicle = TextEditingController();
  final _fromKm = TextEditingController();
  final _toKm = TextEditingController();
  final _notes = TextEditingController();
  String _autoFromKm = '';
  String _lastFarmKey = '';
  String _autoFarmFrom = '';
  String _autoFarmTo = '';
  String _autoSup = '';
  String _autoBranch = '';
  Uint8List? _odoStart;
  Uint8List? _odoEnd;
  final _paidFarm = TextEditingController();
  TimeOfDay? _farmIn;
  TimeOfDay? _farmOut;
  final List<_DLine> _lines = [_DLine()];
  final List<_XRow> _expenses = [];
  bool _saving = false;

  double get _totalExpenses => _expenses.fold(0.0, (s, x) => s + x.amt);
  double get _totalKg =>
      _lines.fold(0.0, (s, l) => s + (l.isPiece ? 0.0 : l._v(l.kg)));
  double get _totalBirds => _lines.fold(0.0, (s, l) => s + l._v(l.birds));

  @override
  void initState() {
    super.initState();
    final x = widget.existing;
    if (x == null) {
      _date = widget.initialDate ?? DateTime.now();

      _vehicle.addListener(() {
        final last = widget.options.lastKmByVehicle[_vehicle.text.trim()];
        if (last == null || last <= 0) return;
        final cur = _fromKm.text.trim();
        if (cur.isEmpty || cur == _autoFromKm) {
          _autoFromKm = _blank0(last);
          _fromKm.text = _autoFromKm;
        }
      });
      _farm.addListener(() {
        final key = _farm.text.trim().toLowerCase();
        if (key == _lastFarmKey) return;
        _lastFarmKey = key;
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
        if (km == null) return;
        final f = _fromKm.text.trim();
        if (km.fromKm > 0 && (f.isEmpty || f == _autoFarmFrom)) {
          _autoFarmFrom = _blank0(km.fromKm);
          _fromKm.text = _autoFarmFrom;
        }
        final t = _toKm.text.trim();
        if (km.toKm > 0 && (t.isEmpty || t == _autoFarmTo)) {
          _autoFarmTo = _blank0(km.toKm);
          _toKm.text = _autoFarmTo;
        }
      });
      return;
    }
    _date = DateTime.tryParse(x.date) ?? parseAppDate(x.date) ?? DateTime.now();
    _vendor = x.vendorName;
    _billNo.text = x.billNo;
    _farm.text = x.farm;
    _supervisor.text = x.supervisor;
    _branch.text = x.branchName;
    _vehicle.text = x.vehicleNo;
    _fromKm.text = _blank0(x.fromKm);
    _toKm.text = _blank0(x.toKm);
    _notes.text = x.notes;
    _paidFarm.text = _blank0(x.paidToFarm);
    _farmIn = parseClock(x.farmTimeIn);
    _farmOut = parseClock(x.farmTimeOut);
    for (final l in _lines) {
      l.dispose();
    }
    _lines
      ..clear()
      ..addAll([
        for (final it in x.items)
          _DLine()
            ..item = it.itemName
            ..size = _normSize(it.size)
            ..unit = it.unit
            ..birds.text = _blank0(it.birds)
            ..kg.text = _blank0(it.kg)
            ..load.text = _blank0(it.loadWeight)
            ..empty.text = _blank0(it.emptyWeight)
            ..box.text = _blank0(it.noOfTare)
            ..legacy = it.sets.isEmpty && (it.noOfTare > 0 || it.birds > 0)
            ..sets.addAll([
              for (final s in it.sets)
                _SetRow()
                  ..boxes.text = _blank0(s.boxes)
                  ..perBox.text = _blank0(s.perBox),
            ])
            ..savedSlipIds.addAll(it.slipIds),
      ]);
    if (_lines.isEmpty) _lines.add(_DLine());
    for (final e in x.expenses) {
      _expenses.add(_XRow()
        ..head.text = e.head
        ..amount.text = _blank0(e.amount));
    }
  }

  @override
  void dispose() {
    for (final c in [_billNo, _farm, _supervisor, _branch, _vehicle, _fromKm, _toKm, _notes, _paidFarm]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    for (final x in _expenses) {
      x.dispose();
    }
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickDate() async {
    final p = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (mounted && (p != null)) setState(() => _date = p);
  }

  Future<void> _pickVendor() async {
    final v = await pickFromList(context, 'Select vendor', widget.options.vendors);
    if (mounted && (v != null)) setState(() => _vendor = v);
  }

  Future<void> _pickItem(_DLine l) async {
    final names = widget.options.items.map((i) => i.name).toList();
    final v = await pickWithPhotos(context, 'Select item', names);
    if (v == null) return;
    if (mounted) setState(() {
      l.item = v;
      // Same as the web: picking a stock item takes that item's unit (Kg / Piece).
      for (final o in widget.options.items) {
        if (o.name.trim().toLowerCase() == v.trim().toLowerCase()) {
          _setUnit(l, o.unit.toLowerCase().startsWith('p') ? 'piece' : 'kg');
          break;
        }
      }
    });
  }

  /// Kg / Piece toggle. Pieces have no load, box or weighing lines, so those are cleared.
  void _setUnit(_DLine l, String unit) {
    if (l.unit == unit) return;
    l.unit = unit;
    if (unit == 'piece') {
      l.load.clear();
      l.empty.clear();
      l.box.clear();
      l.legacy = false;
      for (final s in l.sets) {
        s.dispose();
      }
      l.sets.clear();
    }
  }

  Widget _unitToggle(_DLine l) {
    Widget btn(String unit, String label) {
      final active = l.unit == unit;
      return GestureDetector(
        onTap: () => setState(() => _setUnit(l, unit)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: active ? AppColors.primary : AppColors.textMuted)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
          color: AppColors.bgPage, borderRadius: BorderRadius.circular(6)),
      child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [btn('kg', 'Kg'), btn('piece', 'Pc')]),
    );
  }

  /// Total Birds / Kg / Box and the averages (same strip as the web items section).
  Widget _statsBar() {
    double sum(TextEditingController Function(_DLine) f) =>
        _lines.fold(0.0, (t, l) => t + l._v(f(l)));
    final birds = _totalBirds;
    final boxes = sum((l) => l.box);
    final empty = sum((l) => l.empty);
    final load = sum((l) => l.load);
    final kg = _lines.fold(0.0, (t, l) => t + (l.isPiece ? 0.0 : l._v(l.kg)));
    String avg(double a, double b) =>
        a > 0 && b > 0 ? '${(a / b).toStringAsFixed(3)} kg' : '—';
    Widget chip(String k, String v) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(8)),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(k,
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.textMuted)),
                Text(v,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800)),
              ]),
        );
    return Wrap(spacing: 8, runSpacing: 8, children: [
      chip('Total Birds', _qty(birds)),
      chip('Total Kg', kg.toStringAsFixed(2)),
      chip('Total Box', _qty(boxes)),
      chip('Avg Empty / Box', avg(empty, boxes)),
      chip('Avg Load / Box', avg(load, boxes)),
      chip('Avg Wt', avg(kg, birds)),
    ]);
  }

  void _recalcKg(_DLine l) {
    if (l.load.text.trim().isEmpty && l.empty.text.trim().isEmpty) return;
    final live = (l._v(l.load) - l._v(l.empty));
    l.kg.text = live > 0 ? _qty(double.parse(live.toStringAsFixed(2))) : '';
    setState(() {});
  }

  /// Weights popup: ONE box's load / empty weight x No. of Box (same as the web helper).
  Future<void> _openWeights(_DLine l) async {
    final res = await showTareWeightsSheet(
      context,
      birdsPerBox: true,
      carryBox: l._v(l.empty),
      carryLoad: l._v(l.load),
      carryBirds: l._v(l.birds),
      carryNoOfBox: l._v(l.box),
    );
    if (res == null || !mounted) return;
    String f(double x) => x > 0 ? _qty(double.parse(x.toStringAsFixed(2))) : '';
    setState(() {
      l.load.text = f(res.load);
      l.empty.text = f(res.box);
      l.box.text = f(res.noOfBox);
      if (res.birds > 0) l.birds.text = f(res.birds);
      if (res.load > 0 || res.box > 0) l.kg.text = f(res.live);
    });
  }

  /// Boxes x birds-per-box lines -> total boxes + total birds.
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
    if (mounted) setState(() {
      if (isIn) {
        _farmIn = t;
      } else {
        _farmOut = t;
      }
    });
  }

  Widget _bigNum(TextEditingController c, String label,
          {void Function(String)? onChanged, bool decimal = false}) =>
      TextField(
        controller: c,
        onChanged: onChanged,
        textAlign: TextAlign.center,
        keyboardType: decimal
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.number,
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

  Widget _setsBlock(_DLine l, {bool header = true}) {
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
          if (header) ...[
            const Text('Boxes & birds  ·  பெட்டி & கோழி',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
          ],
          const Text(
              'Same birds in every box? Fill one line.\nDifferent counts? Add another line.',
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
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        imageQuality: 70,
      );
      if (f == null) return;
      final bytes = normalizeSlipJpeg(await f.readAsBytes());
      if (!mounted) return;
      setState(() => l.slips.add(bytes));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not open the camera')));
    }
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: AppColors.primary),
              ),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _pickerField({
    required String label,
    required String value,
    required VoidCallback onTap,
    required IconData icon,
    bool placeholder = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
          child: Text(
            value,
            style: TextStyle(color: placeholder ? AppColors.textMuted : null),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _num(
    TextEditingController c,
    String label, {
    void Function(String)? onChanged,
    IconData? icon,
  }) =>
      TextField(
        controller: c,
        onChanged: onChanged,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon != null ? Icon(icon) : null,
        ),
      );

  Widget _totalChip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: AppColors.primary),
          const SizedBox(width: 5),
          Text(text,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary)),
        ]),
      );

  Widget _lineCard(int i) {
    final l = _lines[i];
    final live = l._v(l.kg);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text('${i + 1}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.item.isEmpty ? 'New item' : l.item,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _unitToggle(l),
                const SizedBox(width: 6),
                if (live > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('${_qty(live)} ${l.isPiece ? 'pc' : 'kg'}',
                        style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600)),
                  ),
                if (_lines.length > 1)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: AppColors.danger, size: 20),
                    onPressed: () {
                      final removed = _lines.removeAt(i);
                      setState(() {});
                      WidgetsBinding.instance
                          .addPostFrameCallback((_) => removed.dispose());
                    },
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _pickItem(l),
                          borderRadius: BorderRadius.circular(8),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'Item',
                              prefixIcon: l.item.isEmpty
                                  ? const Icon(Icons.inventory_2_outlined)
                                  : Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: NamePhoto(
                                          name: l.item, size: 32, radius: 8),
                                    ),
                            ),
                            child: Text(
                              l.item.isEmpty ? 'Select item' : l.item,
                              style: TextStyle(
                                  color: l.item.isEmpty ? AppColors.textMuted : null),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        value: l.size,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Size'),
                        items: const [
                          DropdownMenuItem(value: '', child: Text('—')),
                          DropdownMenuItem(value: 'BIG', child: Text('Big')),
                          DropdownMenuItem(value: 'SMALL', child: Text('Small')),
                        ],
                        onChanged: (v) => setState(() => l.size = v ?? ''),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!l.isPiece) ...[
                  _setsBlock(l),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        child: _num(l.load, 'Load wt (kg)',
                            icon: Icons.arrow_downward_rounded,
                            onChanged: (_) => _recalcKg(l))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _num(l.empty, 'Empty wt (kg)',
                            icon: Icons.arrow_upward_rounded,
                            onChanged: (_) => _recalcKg(l))),
                  ]),
                  const SizedBox(height: 10),
                  // Old entries (no box lines) keep the two manual boxes.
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
                  const SizedBox(height: 6),
                  TareWeightsButton(
                    onPressed: () => _openWeights(l),
                    load: l._v(l.load),
                    box: l._v(l.empty),
                    noOfBox: l._v(l.box),
                  ),
                ] else
                  _num(l.birds, 'No. of birds',
                      icon: Icons.egg_alt_outlined,
                      onChanged: (_) => setState(() {})),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _num(l.kg, l.isPiece ? 'Pieces (pc)' : 'Net weight (kg)',
                        icon: Icons.scale_outlined,
                        onChanged: (_) => setState(() {})),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () => _addSlipPhoto(l),
                      borderRadius: BorderRadius.circular(8),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Weight slip',
                          prefixIcon: (l.slips.length + l.savedSlipIds.length) > 0
                              ? const Icon(Icons.check_circle, color: AppColors.primary)
                              : const Icon(Icons.photo_camera_outlined),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(
                          (l.slips.length + l.savedSlipIds.length) > 0
                              ? '${l.slips.length + l.savedSlipIds.length} photo(s)'
                              : 'Add photo',
                          style: TextStyle(
                            color: (l.slips.length + l.savedSlipIds.length) > 0
                                ? AppColors.primary
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ]),
                if (l.savedSlipIds.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 6, children: [
                      for (var s = 0; s < l.savedSlipIds.length; s++)
                        InputChip(
                          avatar: const Icon(Icons.receipt_long_outlined, size: 16),
                          label: Text('Saved photo ${s + 1}'),
                          onDeleted: () => setState(() => l.savedSlipIds.removeAt(s)),
                        ),
                    ]),
                  ),
                if (l.slips.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SizedBox(
                      height: 84,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: l.slips.length,
                        itemBuilder: (context, index) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.memory(
                                    l.slips[index],
                                    width: 84,
                                    height: 84,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  child: GestureDetector(
                                    onTap: () {
                                      setState(() => l.slips.removeAt(index));
                                    },
                                    child: const CircleAvatar(
                                      radius: 11,
                                      backgroundColor: Colors.black54,
                                      child: Icon(Icons.close, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _expenseSection() {
    return _sectionCard(
      title: 'Additional expenses',
      icon: Icons.payments_outlined,
      children: [
        if (_expenses.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Toll, loading, unloading, tea … anything you paid on this trip.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ),
        for (var i = 0; i < _expenses.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: SuggestText(
                    label: 'Expense',
                    controller: _expenses[i].head,
                    options: widget.options.expenseHeads,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: _num(_expenses[i].amount, 'Amount (₹)',
                      onChanged: (_) => setState(() {})),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: AppColors.danger, size: 20),
                  onPressed: () {
                    final removed = _expenses.removeAt(i);
                    setState(() {});
                    WidgetsBinding.instance
                        .addPostFrameCallback((_) => removed.dispose());
                  },
                ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _expenses.add(_XRow())),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add expense'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md)),
          ),
        ),
        if (_totalExpenses > 0) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Text('Total ₹${_qty(_totalExpenses)}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ],
    );
  }

  Future<void> _save() async {
    if (_vendor.isEmpty) return _toast('Select the vendor');
    final valid = _lines.where((l) => l.item.isNotEmpty).toList();
    if (valid.isEmpty) return _toast('Add at least one item');
    if (!valid.any((l) => l._v(l.kg) > 0 || l._v(l.birds) > 0)) {
      return _toast('Enter the birds or kg');
    }
    for (final x in _expenses) {
      if (x.amt > 0 && x.head.text.trim().isEmpty) {
        return _toast('Enter the expense name for each amount');
      }
    }
    final body = {
      'date': _iso(_date),
      'vendorName': _vendor,
      'billNo': _billNo.text.trim(),
      'farm': _farm.text.trim(),
      'supervisor': _supervisor.text.trim(),
      'branchName': _branch.text.trim(),
      'vehicleNo': _vehicle.text.trim(),
      'fromKm': double.tryParse(_fromKm.text.trim()) ?? 0,
      'toKm': double.tryParse(_toKm.text.trim()) ?? 0,
      'notes': _notes.text.trim(),
      'paidToFarm': double.tryParse(_paidFarm.text.trim()) ?? 0,
      'farmTimeIn': clockToStr(_farmIn),
      'farmTimeOut': clockToStr(_farmOut),
      'expenses': [
        for (final x in _expenses.where((x) => x.amt > 0))
          DriverTripExpense(head: x.head.text.trim(), amount: x.amt).toJson(),
      ],
      'items': [
        for (final l in valid)
          DriverDraftItem(
            itemName: l.item,
            size: l.size,
            unit: l.unit,
            birds: l._v(l.birds),
            kg: l._v(l.kg),
            loadWeight: l._v(l.load),
            emptyWeight: l._v(l.empty),
            noOfTare: l._v(l.box),
            sets: l.setModels,
            slipIds: l.savedSlipIds,
          ).toJson(),
      ],
    };
    setState(() => _saving = true);
    try {
      String entryId;
      if (widget.existing != null) {
        await DriverPurchaseService.update(widget.existing!.id, body);
        entryId = widget.existing!.id;
      } else {
        final key = OfflineQueue.newKey();
        try {
          entryId = await DriverPurchaseService.submit(body, key: key);
        } catch (e) {
          if (!OfflineQueue.isOffline(e)) rethrow;
          if (body['billNo'] == widget.options.nextBillNo) body['billNo'] = '';
          final allItemSlips = <int, List<Uint8List>>{};
          for (var i = 0; i < valid.length; i++) {
            if (valid[i].slips.isNotEmpty) {
              allItemSlips[i] = valid[i].slips;
            }
          }
          await OfflineQueue.enqueue(key: key, kind: 'purchase', body: body, itemSlips: allItemSlips, odometers: {
            if (_odoStart != null) 'odo_start': _odoStart!,
            if (_odoEnd != null) 'odo_end': _odoEnd!,
          });
          if (!mounted) return;
          _toast('No network: saved on this phone. It will be sent automatically.');
          Navigator.of(context).pop(true);
          return;
        }
      }
      var failedSlips = 0;
      final updatedItems = <Map<String, dynamic>>[];
      for (var i = 0; i < valid.length; i++) {
        final l = valid[i];
        final slipIds = await uploadSlipsWithIds('purchase', entryId, l.slips);
        failedSlips += (l.slips.length - slipIds.length);
        updatedItems.add(DriverDraftItem(
          itemName: l.item,
          size: l.size,
          unit: l.unit,
          birds: l._v(l.birds),
          kg: l._v(l.kg),
          loadWeight: l._v(l.load),
          emptyWeight: l._v(l.empty),
          noOfTare: l._v(l.box),
            sets: l.setModels,
          slipIds: [...l.savedSlipIds, ...slipIds],
        ).toJson());
      }
      if (valid.any((l) => l.slips.isNotEmpty)) {
        body['items'] = updatedItems;
        await DriverPurchaseService.update(entryId, body);
      }

      for (final o in [('odo_start', _odoStart), ('odo_end', _odoEnd)]) {
        if (entryId.isEmpty || o.$2 == null) continue;
        try {
          final jpegBytes = normalizeSlipJpeg(o.$2!);
          if (jpegBytes.isEmpty) {
            throw Exception('Odometer photo could not be converted to JPEG');
          }
          await DriverSlipService.upload('purchase', entryId, jpegBytes, label: o.$1);
        } catch (e) {
          debugPrint('Odometer upload failed (${o.$1}): $e');
          failedSlips++;
          lastSlipUploadError = e is ApiException ? e.message : e.toString();
        }
      }

      if (!mounted) return;
      _toast(failedSlips > 0
          ? 'Entry saved, but $failedSlips photo(s) failed to upload${lastSlipUploadError.isNotEmpty ? ': $lastSlipUploadError' : ''}'
          : widget.existing != null
              ? 'Entry updated'
              : 'Sent to the accountant for verification');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_err(e, 'Could not submit entry'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalKg = _totalKg;
    final totalBirds = _totalBirds;

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
          title: Text(widget.existing != null ? 'Edit purchase entry' : 'New purchase entry')),
      body: ListView(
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
          const SizedBox(height: 10),
          _statsBar(),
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

      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 12,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (totalKg > 0 || totalBirds > 0) ...[
                Row(
                  children: [
                    _totalChip(Icons.scale_outlined, '${_qty(totalKg)} kg'),
                    const SizedBox(width: 10),
                    _totalChip(Icons.egg_alt_outlined, '${_qty(totalBirds)} birds'),
                    if (_totalExpenses > 0) ...[
                      const SizedBox(width: 10),
                      _totalChip(Icons.payments_outlined, '₹${_qty(_totalExpenses)} exp'),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
              ],
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md)),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(widget.existing != null ? 'Save changes' : 'Send for verification'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}