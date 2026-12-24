import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/driver_sale_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/driver_sale_service.dart';
import '../../services/driver_slip_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/name_photo.dart';
import '../../widgets/tare_weights_sheet.dart';
import 'dart:typed_data';
import '../../widgets/slip_photos.dart';
import '../../services/offline_queue.dart';
import '../auth/login_screen.dart';
import 'driver_purchase_screen.dart' show pickFromList, SuggestText;
import 'dead_birds_sheet.dart';
import 'driver_purchase_view.dart' show parseClock, clockToStr, clock12;
import 'driver_sale_bill_page.dart';
import '../../services/sale_bill_service.dart';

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

// ──────────────────────────────────────────────────────────────────
// LIST — the driver's own wholesale deliveries and their status
// ──────────────────────────────────────────────────────────────────
class DriverSaleScreen extends StatefulWidget {
  const DriverSaleScreen({super.key});

  @override
  State<DriverSaleScreen> createState() => _DriverSaleScreenState();
}

class _DriverSaleScreenState extends State<DriverSaleScreen> {
  DriverSaleList? _data;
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
      final d = await DriverSaleService.loadMine();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load your deliveries'));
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

  Future<void> _openForm({bool paymentOnly = false}) async {
    final d = _data;
    if (d == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DriverSaleFormPage(
          options: d.options,
          driverName: d.driverName,
          paymentOnly: paymentOnly,
          initialDate: _selectedDate),
    ));
    if (saved == true) _load();
  }

  Future<void> _cancel(DriverSaleDraft e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this entry?'),
        content: Text(e.isPayment
            ? '${e.customerName} · ₹${_qty(e.advanceAmount)} will be withdrawn.'
            : '${e.customerName} · ${_qty(e.totalKg)} kg will be withdrawn.'),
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
      await DriverSaleService.cancel(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not cancel'))));
    }
  }

  Future<void> _edit(DriverSaleDraft e) async {
    final d = _data;
    if (d == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DriverSaleFormPage(
          options: d.options, driverName: d.driverName, existing: e),
    ));
    if (saved == true) _load();
  }

  Future<void> _delete(DriverSaleDraft e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(e.isPayment
            ? '${e.customerName} · ₹${_qty(e.advanceAmount)} will be deleted.'
            : '${e.customerName} · ${_qty(e.totalKg)} kg will be deleted.'),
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
      await DriverSaleService.delete(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not delete'))));
    }
  }

  (String, Color, Color) _pill(DriverSaleDraft e) {
    switch (e.status) {
      case 'entered':
        final word = e.isPayment ? 'Recorded' : 'Billed';
        return (e.resultBillNo.isNotEmpty ? '$word · ${e.resultBillNo}' : word,
            AppColors.primary, AppColors.primaryLight);
      case 'rejected':
        return ('Rejected', AppColors.red, AppColors.redLight);
      case 'cancelled':
        return ('Cancelled', AppColors.textMuted, AppColors.bgPage);
      default:
        return ('With accountant', AppColors.amber, AppColors.amberLight);
    }
  }

  Future<void> _dead(DriverSaleDraft e) async {
    await showSaleDeadSheet(context, e);
    if (mounted) _load();
  }

  Widget _tile(DriverSaleDraft e) {
    final p = _pill(e);
    final itemNames = e.items.map((i) => i.itemName).toSet().join(', ');
    final leadIcon = e.isPayment
        ? Icons.account_balance_wallet_outlined
        : Icons.storefront_outlined;

    return Container(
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
                _leadingBadge(leadIcon),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.customerName,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          _metaChip(Icons.calendar_today_rounded, _show(e.date)),
                          if (e.isPayment) ...[
                            if (e.advanceMode.isNotEmpty)
                              _metaChip(Icons.payments_outlined, e.advanceMode),
                          ] else ...[
                            _metaChip(Icons.egg_alt_outlined,
                                '${_qty(e.totalBirds)} birds'),
                            if (e.vehicleNo.isNotEmpty)
                              _metaChip(
                                  Icons.directions_car_outlined, e.vehicleNo),
                            if (e.billNo.isNotEmpty)
                              _metaChip(
                                  Icons.receipt_long_outlined, 'Bill ${e.billNo}'),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                    e.isPayment
                        ? '₹${_qty(e.advanceAmount)}'
                        : '${_qty(e.totalKg)} kg',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if ((!e.isPayment && itemNames.isNotEmpty) ||
              (e.isPayment && e.notes.isNotEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                if (!e.isPayment && itemNames.isNotEmpty) _softTag(itemNames),
                if (e.isPayment && e.notes.isNotEmpty) _softTag(e.notes),
              ]),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Flexible(child: StatusPill(label: p.$1, fg: p.$2, bg: p.$3)),
                const Spacer(),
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
                if (!e.isPayment && !e.isRejected && e.status != 'cancelled')
                  TextButton.icon(
                    onPressed: () => _dead(e),
                    icon: const Icon(Icons.warning_amber_rounded, size: 18),
                    label: Text((e.mortality > e.deadAtCustomer ? e.mortality : e.deadAtCustomer) > 0
                        ? 'Dead: ${_qty(e.mortality > e.deadAtCustomer ? e.mortality : e.deadAtCustomer)}'
                        : 'Dead birds'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor:
                          (e.mortality > 0 || e.deadAtCustomer > 0)
                              ? AppColors.red
                              : AppColors.textSecondary,
                    ),
                  ),
                if (e.isPending) ...[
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
              ],
            ),
          ),
          if (e.isRejected && e.rejectReason.isNotEmpty)
            _rejectBanner(e.rejectReason),
        ],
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
    final all = _data?.drafts ?? const <DriverSaleDraft>[];

    final forDay = all.where((e) => _sameDay(e.date, _selectedDate)).toList();
    final list = forDay.where((e) {
      if (_status != 'all' && e.status != _status) return false;
      if (_query.trim().isEmpty) return true;
      return matchesQuery(_query, [e.customerName, e.billNo, e.vehicleNo, e.date, e.status]);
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
              hint: 'Search customer, bill no or date',
              onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _status,
            onChanged: (v) => setState(() => _status = v),
            options: const [
              SegmentOption(value: 'all', label: 'All'),
              SegmentOption(value: 'pending', label: 'Pending'),
              SegmentOption(value: 'entered', label: 'Billed'),
              SegmentOption(value: 'rejected', label: 'Rejected'),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.storefront_outlined,
              message: _isToday
                  ? 'No deliveries yet for today'
                  : 'No deliveries for ${_show(_iso(_selectedDate))}',
              hint: _isToday
                  ? 'Tap “New delivery” after unloading, or “Payment only” if you just collected money'
                  : 'Change the date above, or tap “New delivery”',
            )
          else
            for (final e in list) _tile(e),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('Wholesale deliveries'),
        actions: [
          IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout_rounded), onPressed: _logout),
        ],
      ),
      body: body,
      floatingActionButton: _data == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'sale_payment_only',
                  onPressed: () => _openForm(paymentOnly: true),
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primary,
                  icon: const Icon(Icons.currency_rupee_rounded),
                  label: const Text('Payment only'),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.extended(
                  heroTag: 'sale_new_delivery',
                  onPressed: _openForm,
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New delivery'),
                ),
              ],
            ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// FORM
// ──────────────────────────────────────────────────────────────────
class _SLine {
  String item = '';
  String size = '';
  final birds = TextEditingController();
  final kg = TextEditingController();
  final load = TextEditingController();
  final empty = TextEditingController();
  final box = TextEditingController();
  final List<_WRow> rows = []; // one per weighing line on the bill
  final boxWeight = TextEditingController(text: '6.78'); // empty weight of ONE box
  bool legacy = false; // old entry that only has totals
  final List<Uint8List> slips = [];
  final List<String> savedSlipIds = [];

  double v(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  void dispose() {
    birds.dispose();
    kg.dispose();
    load.dispose();
    empty.dispose();
    box.dispose();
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
  final DriverSaleOptions options;
  final String driverName;
  final DriverSaleDraft? existing;
  final bool paymentOnly;
  final DateTime? initialDate;
  const DriverSaleFormPage(
      {super.key,
      required this.options,
      required this.driverName,
      this.existing,
      this.paymentOnly = false,
      this.initialDate});

  @override
  State<DriverSaleFormPage> createState() => _DriverSaleFormPageState();
}

class _DriverSaleFormPageState extends State<DriverSaleFormPage> {
  DateTime _date = DateTime.now();
  String _customer = '';
  late final _billNo = TextEditingController(text: widget.options.nextBillNo);
  final _dcNo = TextEditingController();
  final _vehicle = TextEditingController();
  final _notes = TextEditingController();
  final _advance = TextEditingController();
  String _advanceMode = 'Cash';
  TimeOfDay? _startT;
  TimeOfDay? _closeT;
  final List<_SLine> _lines = [_SLine()];
  bool _saving = false;

  bool get _payOnly => widget.paymentOnly || (widget.existing?.isPayment ?? false);

  double get _totalKg => _lines.fold(0.0, (s, l) => s + l.v(l.kg));
  double get _totalBirds => _lines.fold(0.0, (s, l) => s + l.v(l.birds));
  double get _advanceAmt => double.tryParse(_advance.text.trim()) ?? 0;

  @override
  void initState() {
    super.initState();
    final x = widget.existing;
    if (x == null) {
      _date = widget.initialDate ?? DateTime.now();
      return;
    }
    _date = DateTime.tryParse(x.date) ?? parseAppDate(x.date) ?? DateTime.now();
    _customer = x.customerName;
    _billNo.text = x.billNo;
    _dcNo.text = x.dcNo;
    _vehicle.text = x.vehicleNo;
    _notes.text = x.notes;
    _startT = parseClock(x.startTime);
    _closeT = parseClock(x.closeTime);
    _advance.text = _blank0(x.advanceAmount);
    if (x.advanceMode.isNotEmpty) _advanceMode = x.advanceMode;
    for (final l in _lines) {
      l.dispose();
    }
    _lines
      ..clear()
      ..addAll([
        for (final it in x.items)
          _SLine()
            ..item = it.itemName
            ..size = _normSize(it.size)
            ..birds.text = _blank0(it.birds)
            ..kg.text = _blank0(it.kg)
            ..load.text = _blank0(it.loadWeight)
            ..empty.text = _blank0(it.emptyWeight)
            ..box.text = _blank0(it.noOfTare)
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
      ]);
    if (_lines.isEmpty) _lines.add(_SLine());
  }

  @override
  void dispose() {
    for (final c in [_billNo, _dcNo, _vehicle, _notes, _advance]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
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

  Future<void> _pickCustomer() async {
    final v = await pickFromList(context, 'Select customer', widget.options.customers);
    if (mounted && (v != null)) setState(() => _customer = v);
  }

  Future<void> _pickItem(_SLine l) async {
    final names = widget.options.items.map((i) => i.name).toList();
    final v = await pickWithPhotos(context, 'Select item', names);
    if (mounted && (v != null)) setState(() => l.item = v);
  }

  void _recalcKg(_SLine l) {
    if (l.load.text.trim().isEmpty && l.empty.text.trim().isEmpty) return;
    final net = l.v(l.load) - l.v(l.empty);
    l.kg.text = net > 0 ? _qty(double.parse(net.toStringAsFixed(2))) : '';
    setState(() {});
  }

  /// Weights popup: ONE box's load / empty weight x No. of Box (same as the web helper).
  Future<void> _openWeights(_SLine l) async {
    final res = await showTareWeightsSheet(
      context,
      birdsPerBox: true,
      carryBox: l.v(l.empty),
      carryLoad: l.v(l.load),
      carryBirds: l.v(l.birds),
      carryNoOfBox: l.v(l.box),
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

  Future<void> _addSlipPhoto(_SLine l) async {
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
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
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
    Widget? leading,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: InputDecorator(
          decoration: InputDecoration(
              labelText: label,
              prefixIcon: leading != null
                  ? Padding(padding: const EdgeInsets.all(8), child: leading)
                  : Icon(icon)),
          child: Text(
            value,
            style: TextStyle(color: placeholder ? AppColors.textMuted : null),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  Widget _num(TextEditingController c, String label,
          {void Function(String)? onChanged, IconData? icon}) =>
      TextField(
        controller: c,
        onChanged: onChanged,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon != null ? Icon(icon) : null,
        ),
      );

  // ── Line-by-line weighing (same as the paper bill) ─────────────────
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
    if (mounted) setState(() {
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

  Widget _lineCard(int i) {
    final l = _lines[i];
    final net = l.v(l.kg);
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
                          color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.item.isEmpty ? 'New item' : l.item,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (net > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('${_qty(net)} kg',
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
                      WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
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
                      child: _pickerField(
                        label: 'Item',
                        value: l.item.isEmpty ? 'Select item' : l.item,
                        onTap: () => _pickItem(l),
                        icon: Icons.inventory_2_outlined,
                        leading: l.item.isEmpty
                            ? null
                            : NamePhoto(name: l.item, size: 32, radius: 8),
                        placeholder: l.item.isEmpty,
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
                if (l.legacy && !l.hasRows) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: _num(l.load, 'Load wt (kg)',
                          icon: Icons.arrow_downward_rounded, onChanged: (_) => _recalcKg(l))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _num(l.empty, 'Empty wt (kg)',
                          icon: Icons.arrow_upward_rounded, onChanged: (_) => _recalcKg(l))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: _num(l.box, 'No. of box',
                          icon: Icons.inventory_2_outlined)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _num(l.birds, 'No. of birds',
                          icon: Icons.egg_alt_outlined, onChanged: (_) => setState(() {}))),
                ]),
                const SizedBox(height: 6),
                TareWeightsButton(
                  onPressed: () => _openWeights(l),
                  load: l.v(l.load),
                  box: l.v(l.empty),
                  noOfBox: l.v(l.box),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _num(l.kg, 'Net weight (kg)',
                        icon: Icons.scale_outlined, onChanged: (_) => setState(() {})),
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

  Future<void> _save() async {
    if (_customer.isEmpty) return _toast('Select the customer');
    if (_payOnly) return _savePayment();
    final valid = _lines.where((l) => l.item.isNotEmpty).toList();
    if (valid.isEmpty) return _toast('Add at least one item');
    if (!valid.any((l) => l.v(l.kg) > 0 || l.v(l.birds) > 0)) {
      return _toast('Enter the birds or kg');
    }
    final body = {
      'date': _iso(_date),
      'customerName': _customer,
      'billNo': _billNo.text.trim(),
      'dcNo': _dcNo.text.trim(),
      'vehicleNo': _vehicle.text.trim(),
      'startTime': clockToStr(_startT),
      'closeTime': clockToStr(_closeT),
      'notes': _notes.text.trim(),
      if (_advanceAmt > 0) 'advanceAmount': _advanceAmt,
      if (_advanceAmt > 0) 'advanceMode': _advanceMode,
      'items': [
        for (final l in valid)
          DriverSaleItem(
            itemName: l.item,
            size: l.size,
            birds: l.v(l.birds),
            kg: l.v(l.kg),
            loadWeight: l.v(l.load),
            emptyWeight: l.v(l.empty),
            noOfTare: l.v(l.box),
            weighs: l.weighModels,
            boxWeight: l.v(l.boxWeight),
            slipIds: l.savedSlipIds,
          ).toJson(),
      ],
    };
    setState(() => _saving = true);
    try {
      String entryId;
      if (widget.existing != null) {
        await DriverSaleService.update(widget.existing!.id, body);
        entryId = widget.existing!.id;
      } else {
        final key = OfflineQueue.newKey();
        try {
          entryId = await DriverSaleService.submit(body, key: key);
        } catch (e) {
          if (!OfflineQueue.isOffline(e)) rethrow;
          if (body['billNo'] == widget.options.nextBillNo) body['billNo'] = '';
          final allItemSlips = <int, List<Uint8List>>{};
          for (var i = 0; i < valid.length; i++) {
            if (valid[i].slips.isNotEmpty) {
              allItemSlips[i] = valid[i].slips;
            }
          }
          await OfflineQueue.enqueue(
              key: key, kind: 'sale', body: body, itemSlips: allItemSlips);
          if (!mounted) return;
          _toast('No network: saved on this phone. It will be sent automatically.');
          final offlineBill = _billData(valid);
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
                builder: (_) => DriverSaleBillPage(data: offlineBill, justSaved: true)),
            result: true,
          );
          return;
        }
      }
      var failedSlips = 0;
      final updatedItems = <Map<String, dynamic>>[];
      for (var i = 0; i < valid.length; i++) {
        final l = valid[i];
        final slipIds = await uploadSlipsWithIds('sale', entryId, l.slips);
        failedSlips += (l.slips.length - slipIds.length);
        updatedItems.add(DriverSaleItem(
          itemName: l.item,
          size: l.size,
          birds: l.v(l.birds),
          kg: l.v(l.kg),
          loadWeight: l.v(l.load),
          emptyWeight: l.v(l.empty),
          noOfTare: l.v(l.box),
            weighs: l.weighModels,
            boxWeight: l.v(l.boxWeight),
          slipIds: [...l.savedSlipIds, ...slipIds],
        ).toJson());
      }
      if (valid.any((l) => l.slips.isNotEmpty)) {
        body['items'] = updatedItems;
        await DriverSaleService.update(entryId, body);
      }
      if (!mounted) return;
      _toast(failedSlips > 0
          ? 'Entry saved, but $failedSlips slip photo(s) failed to upload${lastSlipUploadError.isNotEmpty ? ': $lastSlipUploadError' : ''}'
          : widget.existing != null
              ? 'Entry updated'
              : 'Sent to the accountant');
      final bill = _billData(valid);
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => DriverSaleBillPage(data: bill, justSaved: true)),
        result: true,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_err(e, 'Could not submit entry'));
    }
  }

  Future<void> _savePayment() async {
    if (_advanceAmt <= 0) return _toast('Enter the amount received');
    final body = {
      'entryType': 'payment',
      'date': _iso(_date),
      'customerName': _customer,
      'notes': _notes.text.trim(),
      'advanceAmount': _advanceAmt,
      'advanceMode': _advanceMode,
      'items': <Map<String, dynamic>>[],
    };
    setState(() => _saving = true);
    try {
      if (widget.existing != null) {
        await DriverSaleService.update(widget.existing!.id, body);
      } else {
        final key = OfflineQueue.newKey();
        try {
          await DriverSaleService.submit(body, key: key);
        } catch (e) {
          if (!OfflineQueue.isOffline(e)) rethrow;
          await OfflineQueue.enqueue(key: key, kind: 'sale', body: body);
          if (!mounted) return;
          _toast('No network: saved on this phone. It will be sent automatically.');
          Navigator.of(context).pop(true);
          return;
        }
      }
      if (!mounted) return;
      _toast(widget.existing != null ? 'Payment updated' : 'Sent to the accountant');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_err(e, 'Could not submit payment'));
    }
  }

  Widget _paymentForm() {
    return ListView(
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
                  'Use this when you only collected money from the customer and did not deliver anything. The accountant will record the receipt.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.amber),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _sectionCard(
          title: 'Payment details',
          icon: Icons.account_balance_wallet_outlined,
          children: [
            _pickerField(
              label: 'Date',
              value: _show(_iso(_date)),
              onTap: _pickDate,
              icon: Icons.calendar_today_rounded,
            ),
            const SizedBox(height: 10),
            _pickerField(
              label: 'Customer',
              value: _customer.isEmpty ? 'Select customer' : _customer,
              onTap: _pickCustomer,
              icon: Icons.person_outline_rounded,
              placeholder: _customer.isEmpty,
            ),
            const SizedBox(height: 10),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Driver',
                prefixIcon: Icon(Icons.badge_outlined),
              ),
              child: Text(widget.driverName),
            ),
            const SizedBox(height: 10),
            _num(_advance, 'Amount received (₹)', icon: Icons.currency_rupee_rounded),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final m in const ['Cash', 'UPI'])
                  ChoiceChip(
                    label: Text(m),
                    selected: _advanceMode == m,
                    onSelected: (_) => setState(() => _advanceMode = m),
                  ),
              ],
            ),
          ],
        ),
        _sectionCard(
          title: 'Notes',
          icon: Icons.notes_rounded,
          children: [
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Optional remarks (e.g. old balance, cheque no)…',
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded),
            label: Text(_saving
                ? 'Saving…'
                : widget.existing != null
                    ? 'Save changes'
                    : 'Send to accountant'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalKg = _totalKg;
    final totalBirds = _totalBirds;

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
          title: Text(_payOnly
              ? (widget.existing != null ? 'Edit payment' : 'Payment received')
              : (widget.existing != null ? 'Edit delivery entry' : 'New delivery entry'))),
      body: _payOnly
          ? _paymentForm()
          : ListView(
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
                    'This goes to the wholesale accountant, who prices and bills it. Nothing is added to sales or stock until then.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.amber),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionCard(
            title: 'Delivery details',
            icon: Icons.storefront_outlined,
            children: [
              _pickerField(
                label: 'Date',
                value: _show(_iso(_date)),
                onTap: _pickDate,
                icon: Icons.calendar_today_rounded,
              ),
              const SizedBox(height: 10),
              _pickerField(
                label: 'Customer',
                value: _customer.isEmpty ? 'Select customer' : _customer,
                onTap: _pickCustomer,
                icon: Icons.person_outline_rounded,
                placeholder: _customer.isEmpty,
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _billNo,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Bill no',
                      prefixIcon: Icon(Icons.receipt_long_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _dcNo,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'DC no',
                      prefixIcon: Icon(Icons.description_outlined),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Driver',
                  prefixIcon: Icon(Icons.badge_outlined),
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
              const SizedBox(height: 10),
              Row(children: [
                _timeBtn('Starting time', _startT, () => _pickTime(true)),
                const SizedBox(width: 10),
                _timeBtn('Closing time', _closeT, () => _pickTime(false)),
              ]),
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
            onPressed: () => setState(() => _lines.add(_SLine())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add item'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
            ),
          ),
          const SizedBox(height: 16),
          _sectionCard(
            title: 'Advance received',
            icon: Icons.account_balance_wallet_outlined,
            children: [
              const Text(
                'Money the customer gave you in advance on this delivery. Leave blank if none.',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 10),
              _num(_advance, 'Advance amount (₹)',
                  icon: Icons.currency_rupee_rounded,
                  onChanged: (_) => setState(() {})),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  for (final m in const ['Cash', 'UPI'])
                    ChoiceChip(
                      label: Text(m),
                      selected: _advanceMode == m,
                      onSelected: (_) => setState(() => _advanceMode = m),
                    ),
                ],
              ),
            ],
          ),
          _sectionCard(
            title: 'Notes',
            icon: Icons.notes_rounded,
            children: [
              TextField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Optional remarks (e.g. shortage)…',
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send_rounded),
              label: Text(_saving
                  ? 'Saving…'
                  : widget.existing != null
                      ? 'Save changes'
                      : 'Send to accountant'),
            ),
          ),
        ],
      ),
    );
  }
}