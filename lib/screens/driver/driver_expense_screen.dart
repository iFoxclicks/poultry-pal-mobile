import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/driver_expense_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/driver_expense_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/name_photo.dart';
import '../../widgets/receipt_widgets.dart';
import '../auth/login_screen.dart';
import 'driver_purchase_screen.dart' show SuggestText, pickFromList;

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _show(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

String _money(double v) =>
    '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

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
// LIST — the driver's own expenses and what happened to them.
// This is its own page (a tab of the driver home), separate from Purchase.
// ──────────────────────────────────────────────────────────────────
class DriverExpenseScreen extends StatefulWidget {
  const DriverExpenseScreen({super.key});

  @override
  State<DriverExpenseScreen> createState() => _DriverExpenseScreenState();
}

class _DriverExpenseScreenState extends State<DriverExpenseScreen> {
  DriverExpenseList? _data;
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
      final d = await DriverExpenseService.loadMine();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e, 'Could not load your expenses'));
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
      builder: (_) => DriverExpenseFormPage(
        options: d.options,
        initialDate: _selectedDate,
        recentHeads: [for (final x in d.expenses) x.head],
      ),
    ));
    if (saved == true) _load();
  }

  Future<void> _cancel(DriverExpense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this expense?'),
        content: Text('${e.head} · ${_money(e.amount)} will be withdrawn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel expense', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DriverExpenseService.cancel(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not cancel'))));
    }
  }

  Future<void> _edit(DriverExpense e) async {
    final d = _data;
    if (d == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => DriverExpenseFormPage(options: d.options, existing: e),
    ));
    if (saved == true) _load();
  }

  Future<void> _delete(DriverExpense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this expense?'),
        content: Text('${e.head} · ${_money(e.amount)} will be deleted.'),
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
      await DriverExpenseService.delete(e.id);
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_err(err, 'Could not delete'))));
    }
  }

  (String, Color, Color) _pill(DriverExpense e) {
    switch (e.status) {
      case 'added':
        return (e.resultBillNo.isNotEmpty ? 'Added · ${e.resultBillNo}' : 'Added to Expense',
            AppColors.primary, AppColors.primaryLight);
      case 'rejected':
        return ('Rejected', AppColors.red, AppColors.redLight);
      case 'cancelled':
        return ('Cancelled', AppColors.textMuted, AppColors.bgPage);
      default:
        return ('With accountant', AppColors.amber, AppColors.amberLight);
    }
  }

  Widget _tile(DriverExpense e) {
    final p = _pill(e);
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
                NamePhoto(
                    name: e.head,
                    size: 44,
                    fallback: Icons.receipt_long_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.head,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          _metaChip(Icons.calendar_today_rounded, _show(e.date)),
                          if (e.vehicleNo.isNotEmpty)
                            _metaChip(Icons.local_shipping_outlined, e.vehicleNo),
                          if (e.vendorName.isNotEmpty)
                            _metaChip(Icons.route_rounded, e.vendorName),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(_money(e.amount),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          if (e.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.bgPage,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(e.notes,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.textSecondary)),
              ),
            ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                Flexible(child: StatusPill(label: p.$1, fg: p.$2, bg: p.$3)),
                const Spacer(),
                if (e.hasReceipt)
                  IconButton(
                    tooltip: 'Receipts',
                    visualDensity: VisualDensity.compact,
                    icon: Badge(
                      label: Text('${e.receiptCount}'),
                      isLabelVisible: e.receiptCount > 1,
                      child: const Icon(Icons.attach_file_rounded, size: 20),
                    ),
                    onPressed: () => showReceiptViewer(context, e.id, e.receiptIds,
                        title: '${e.head} receipt'),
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
    final all = _data?.expenses ?? const <DriverExpense>[];

    final forDay = all.where((e) => _sameDay(e.date, _selectedDate)).toList();
    final list = forDay.where((e) {
      if (_status != 'all' && e.status != _status) return false;
      if (_query.trim().isEmpty) return true;
      return matchesQuery(_query,
          [e.head, e.vehicleNo, e.vendorName, e.notes, e.date, e.status]);
    }).toList();
    final pendingTotal =
        forDay.where((e) => e.isPending).fold<double>(0, (s, e) => s + e.amount);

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
          if (pendingTotal > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amberLight,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Text(
                '${_money(pendingTotal)} waiting for the accountant',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.amber),
              ),
            ),
          SearchField(
              hint: 'Search head, vehicle or date',
              onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _status,
            onChanged: (v) => setState(() => _status = v),
            options: const [
              SegmentOption(value: 'all', label: 'All'),
              SegmentOption(value: 'pending', label: 'Pending'),
              SegmentOption(value: 'added', label: 'Added'),
              SegmentOption(value: 'rejected', label: 'Rejected'),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.local_gas_station_outlined,
              message: _isToday
                  ? 'No expenses yet for today'
                  : 'No expenses for ${_show(_iso(_selectedDate))}',
              hint: _isToday
                  ? 'Tap “New expense” for diesel, toll, loading and so on'
                  : 'Change the date above, or tap “New expense”',
            )
          else
            for (final e in list) _tile(e),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout_rounded), onPressed: _logout),
        ],
      ),
      body: body,
      floatingActionButton: _data == null
          ? null
          : FloatingActionButton.extended(
              heroTag: 'new_expense_fab',
              onPressed: _openForm,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New expense'),
            ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// FORM
// ──────────────────────────────────────────────────────────────────
class DriverExpenseFormPage extends StatefulWidget {
  final DriverExpenseOptions options;
  final DriverExpense? existing;
  final DateTime? initialDate;
  final List<String> recentHeads;
  const DriverExpenseFormPage(
      {super.key,
      required this.options,
      this.existing,
      this.initialDate,
      this.recentHeads = const []});

  @override
  State<DriverExpenseFormPage> createState() => _DriverExpenseFormPageState();
}

class _DriverExpenseFormPageState extends State<DriverExpenseFormPage> {
  static const int _maxPhotoBytes = 2 * 1024 * 1024;

  DateTime _date = DateTime.now();
  final _head = TextEditingController();
  final _amount = TextEditingController();
  final _vehicle = TextEditingController();
  final _notes = TextEditingController();
  DriverExpenseTrip? _trip;
  bool _saving = false;
  late final ReceiptController _receipt =
      ReceiptController(existingIds: widget.existing?.receiptIds ?? const []);

  @override
  void initState() {
    super.initState();
    NamePhotoCache.ensureLoaded();
    final x = widget.existing;
    if (x == null) {
      _date = widget.initialDate ?? DateTime.now();
      return;
    }
    _date = DateTime.tryParse(x.date) ?? parseAppDate(x.date) ?? DateTime.now();
    _head.text = x.head;
    _amount.text = x.amount == x.amount.roundToDouble()
        ? x.amount.toStringAsFixed(0)
        : x.amount.toStringAsFixed(2);
    _vehicle.text = x.vehicleNo;
    _notes.text = x.notes;
    for (final t in widget.options.trips) {
      if (t.id == x.purchaseDraftId) _trip = t;
    }
  }

  @override
  void dispose() {
    for (final c in [_head, _amount, _vehicle, _notes]) {
      c.dispose();
    }
    _receipt.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  int _decodedBase64Size(String b64) {
    final raw = b64.contains(',') ? b64.substring(b64.indexOf(',') + 1) : b64;
    if (raw.isEmpty) return 0;
    final padding = raw.endsWith('==') ? 2 : (raw.endsWith('=') ? 1 : 0);
    return (raw.length * 3 ~/ 4) - padding;
  }

  Future<void> _pickDate() async {
    final p = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (mounted && (p != null)) setState(() => _date = p);
  }

  String _tripLabel(DriverExpenseTrip t) =>
      '${t.vendorName} · ${_show(t.date)}${t.vehicleNo.isNotEmpty ? ' · ${t.vehicleNo}' : ''}';

  Future<void> _pickTrip() async {
    const none = 'No trip (general expense)';
    final labels = [none, for (final t in widget.options.trips) _tripLabel(t)];
    final v = await pickFromList(context, 'Which trip is this for?', labels);
    if (v == null) return;
    if (mounted) setState(() {
      if (v == none) {
        _trip = null;
      } else {
        _trip = widget.options.trips.firstWhere((t) => _tripLabel(t) == v);
        if (_vehicle.text.trim().isEmpty && _trip!.vehicleNo.isNotEmpty) {
          _vehicle.text = _trip!.vehicleNo;
        }
      }
    });
  }

  // Heads this driver uses most often (from their own expenses) first,
  // then the rest of the list; only a handful shown as one-tap chips.
  List<String> get _quickHeads {
    final all = widget.options.heads;
    if (all.isEmpty) return const [];
    final counts = <String, int>{};
    for (final h in widget.recentHeads) {
      final m = all.firstWhere((a) => a.toLowerCase() == h.toLowerCase(),
          orElse: () => '');
      if (m.isNotEmpty) counts[m] = (counts[m] ?? 0) + 1;
    }
    final byUse = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final rest = all.where((h) => !counts.containsKey(h));
    return [...byUse, ...rest].take(6).toList();
  }

  Future<void> _pickHead() async {
    final v = await _pickExpenseHead(context, widget.options.heads);
    if (mounted && (v != null)) setState(() => _head.text = v);
  }

  Widget _headField() {
    final h = _head.text.trim();
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: _pickHead,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Expense head',
          suffixIcon: Icon(Icons.keyboard_arrow_down_rounded),
        ),
        child: h.isEmpty
            ? const Text('Tap to choose',
                style: TextStyle(color: AppColors.textMuted, fontSize: 15))
            : Row(children: [
                NamePhoto(
                    name: h,
                    size: 28,
                    radius: 7,
                    fallback: Icons.receipt_long_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(h,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ]),
      ),
    );
  }

  Future<void> _save() async {
    final head = _head.text.trim();
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (head.isEmpty) return _toast('Enter the expense head (diesel, toll ...)');
    if (amount <= 0) return _toast('Enter an amount greater than 0');

    final toUpload = _receipt.newBase64;
    for (var i = 0; i < toUpload.length; i++) {
      final size = _decodedBase64Size(toUpload[i]);
      if (size > _maxPhotoBytes) {
        final mb = (size / (1024 * 1024)).toStringAsFixed(1);
        return _toast('Photo ${i + 1} is ${mb}MB — each photo must be 2MB or smaller.');
      }
    }

    final body = {
      'date': _iso(_date),
      'head': head,
      'amount': amount,
      'vehicleNo': _vehicle.text.trim(),
      'notes': _notes.text.trim(),
      if (_trip != null) 'purchaseDraftId': _trip!.id,
      if (toUpload.isNotEmpty) 'receiptPhotos': toUpload,
      if (_receipt.removedIds.isNotEmpty) 'removeReceiptIds': _receipt.removedIds.toList(),
    };
    setState(() => _saving = true);
    var queued = false;
    try {
      if (widget.existing != null) {
        await DriverExpenseService.update(widget.existing!.id, body);
      } else {
        queued = await DriverExpenseService.submit(body);
      }
      if (!mounted) return;
      _toast(widget.existing != null
          ? 'Expense updated'
          : (queued
              ? 'No internet: saved as a draft. It will be sent automatically.'
              : 'Sent to the accountant'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_err(e, 'Could not submit expense'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: Text(widget.existing != null ? 'Edit expense' : 'New expense')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InkWell(
            onTap: _pickDate,
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Date',
                prefixIcon: Icon(Icons.calendar_today_rounded),
              ),
              child: Text(_show(_iso(_date))),
            ),
          ),
          const SizedBox(height: 12),
          _headField(),
          if (_quickHeads.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in _quickHeads)
                  ChoiceChip(
                    label: Text(h),
                    selected: _head.text.trim().toLowerCase() == h.toLowerCase(),
                    showCheckmark: false,
                    selectedColor: AppColors.primaryLight,
                    side: BorderSide(
                        color: _head.text.trim().toLowerCase() == h.toLowerCase()
                            ? AppColors.primary
                            : Colors.black12),
                    labelStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _head.text.trim().toLowerCase() == h.toLowerCase()
                            ? AppColors.primary
                            : AppColors.textSecondary),
                    onSelected: (_) => setState(() => _head.text = h),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Amount',
              prefixIcon: Icon(Icons.currency_rupee_rounded),
            ),
          ),
          const SizedBox(height: 12),
          SuggestText(
            label: 'Vehicle no (optional)',
            controller: _vehicle,
            options: widget.options.vehicles,
            icon: Icons.local_shipping_outlined,
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: widget.options.trips.isEmpty ? null : _pickTrip,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Trip (optional)',
                prefixIcon: const Icon(Icons.route_rounded),
                helperText: widget.options.trips.isEmpty
                    ? 'No pending purchase entries to link to'
                    : 'Link it to one of your purchase entries so the accountant sees them together',
                helperMaxLines: 2,
              ),
              child: Text(_trip == null ? 'None' : _tripLabel(_trip!)),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Notes (optional)',
              prefixIcon: Icon(Icons.notes_rounded),
            ),
          ),
          const SizedBox(height: 12),
          ReceiptPickerCard(controller: _receipt, expenseId: widget.existing?.id),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded),
            label: Text(widget.existing != null ? 'Save changes' : 'Send to accountant'),
          ),
        ],
      ),
    );
  }
}


// Bottom sheet: search + photo grid of heads. Typing something new offers
// "Use “…”" so a driver can still enter a head that is not on the list.
Future<String?> _pickExpenseHead(BuildContext context, List<String> heads) {
  NamePhotoCache.ensureLoaded();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      var q = '';
      return StatefulBuilder(builder: (ctx, setS) {
        final t = q.trim().toLowerCase();
        final list = heads.where((h) => h.toLowerCase().contains(t)).toList();
        final exact = heads.any((h) => h.toLowerCase() == t);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.7,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Choose expense head',
                        style:
                            TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    onChanged: (v) => setS(() => q = v),
                    decoration: const InputDecoration(
                      hintText: 'Search or type a new head',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                if (t.isNotEmpty && !exact)
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline_rounded,
                        color: AppColors.primary),
                    title: Text('Use “${q.trim()}”'),
                    onTap: () => Navigator.pop(ctx, q.trim()),
                  ),
                Expanded(
                  child: list.isEmpty
                      ? const Center(child: Text('No match on the list'))
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 120,
                            mainAxisExtent: 122,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                          ),
                          itemCount: list.length,
                          itemBuilder: (_, i) => InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            onTap: () => Navigator.pop(ctx, list[i]),
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.md),
                                boxShadow: AppShadow.card,
                              ),
                              child: Column(
                                children: [
                                  NamePhoto(
                                      name: list[i],
                                      size: 48,
                                      fallback: Icons.receipt_long_rounded),
                                  const SizedBox(height: 6),
                                  Flexible(
                                    child: Text(list[i],
                                      maxLines: 2,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                  ),
                                ],
                              ),
                            ),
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