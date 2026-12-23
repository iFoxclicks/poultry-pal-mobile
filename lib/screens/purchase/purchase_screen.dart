import 'cutting_rates_screen.dart';
import 'package:flutter/material.dart';
import '../../models/driver_expense_models.dart';
import '../../models/driver_purchase_models.dart';
import '../../services/driver_purchase_service.dart';
import 'driver_entries_screen.dart';
import 'driver_cash_manage_screen.dart';
import 'driver_trips_screen.dart';
import 'driver_losses_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../models/purchase_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/purchase_entry_service.dart';
import '../../services/purchase_memo_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/bill_weighing_sheet.dart';
import '../../widgets/tare_weights_sheet.dart';

String _money(double v) {
  final hasFraction = (v - v.roundToDouble()).abs() > 0.004;
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: hasFraction ? 2 : 0,
  ).format(v);
}

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

// Helper to format DateTime to dd-mm-yyyy for the Chip
String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

String _showDate(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return _fmtDate(d);
}

String _isoFromDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _errText(Object e, String fallback) =>
    e is ApiException ? e.message : fallback;

const List<String> EXPENSE_PRESETS = [
  'Loading',
  'Transport',
  'Labour',
  'Unloading',
  'Packing',
  'Commission',
  'Misc',
];

String _normalizeSize(String raw) {
  final v = raw.trim().toUpperCase();
  if (v == 'BIG' || v == 'SMALL') return v;
  return '';
}

String _sizeLabel(String raw) {
  switch (raw.trim().toUpperCase()) {
    case 'BIG':
      return 'Big';
    case 'SMALL':
      return 'Small';
    default:
      return raw;
  }
}

/// Null-safe splitter for comma-separated multi-values.
List<String> _splitMulti(String? v) =>
    (v ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

class _RateEntry {
  final double rate;
  final String unit;
  final String date;
  const _RateEntry(this.rate, this.unit, this.date);
}

// ──────────────────────────────────────────────────────────────────
// Shared small widgets for the Charges/Details UI
// ──────────────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color? color;

  const _SectionHeader({
    required this.icon,
    required this.title,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: c.withOpacity(0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: c),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _SoftDivider extends StatelessWidget {
  const _SoftDivider();
  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 14),
        color: AppColors.border.withOpacity(0.7),
      );
}

class _HintPill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _HintPill({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: AppColors.primary),
            const SizedBox(width: 4),
            Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      );
}

// ──────────────────────────────────────────────────────────────────
// LIST
// ──────────────────────────────────────────────────────────────────
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  PurchaseListResult? _result;
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  String _scope = 'retail';
  String _query = '';
  DateTimeRange? _dateFilter;

  AppUser? get _user => context.read<AuthProvider>().user;
  bool get _isAdmin => _user?.isAdmin ?? false;
  String get _channel =>
      _isAdmin ? _scope : (_user?.isAccountant == true ? 'wholesale' : 'retail');
  bool get _isWholesale => _channel == 'wholesale';

  int _driverPending = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Driver entries are for the wholesale accountant (and admin in the wholesale view) only.
  bool get _canVerifyDriver =>
      _isWholesale && (_isAdmin || _user?.isAccountant == true);
  bool get _showDriverEntries => _canVerifyDriver;

  Future<void> _loadDriverCount() async {
    if (!_showDriverEntries) return;
    try {
      final l = await DriverPurchaseService.loadForReview(status: 'pending');
      if (mounted) setState(() => _driverPending = l.length);
    } catch (_) {}
  }

  Future<void> _verifyDriverDraft(DriverDraft d) async {
    final res = _result;
    if (res == null) return;
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PurchaseFormPage(
        channel: 'wholesale',
        options: res.options,
        history: res.entries,
        prefill: d.toPurchaseEntry(),
        driverDraftId: d.id,
      ),
    ));
  }

  Future<void> _openDriverEntries() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => DriverEntriesScreen(
        onVerify: _verifyDriverDraft,
        // canReceive: true,
        isAdmin: _isAdmin,
      ),
    ));
    if (!mounted) return;
    _loadDriverCount();
    _load();
  }

  Future<void> _load() async {
    _loadDriverCount();
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await PurchaseEntryService.load(scope: _isAdmin ? _scope : null);
      if (mounted && id == _requestId) setState(() => _result = res);
    } catch (e) {
      if (mounted && id == _requestId) {
        setState(() => _error = _errText(e, 'Could not load purchases'));
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _changeScope(String v) {
    if (v == _scope) return;
    setState(() {
      _scope = v;
      _result = null;
    });
    _load();
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDialog<DateTimeRange>(
      context: context,
      builder: (ctx) => CustomDateRangePicker(
        initialDateRange: _dateFilter,
        firstDate: DateTime(2020),
        lastDate: now,
      ),
    );
    if (picked != null) {
      setState(() => _dateFilter = picked);
    }
  }

  void _clearDateFilter() {
    setState(() => _dateFilter = null);
  }

  List<PurchaseEntry> get _filtered {
    var all = _result?.entries ?? const <PurchaseEntry>[];

    // Apply Date Filter
    if (_dateFilter != null) {
      final start = DateTime(_dateFilter!.start.year, _dateFilter!.start.month, _dateFilter!.start.day);
      final end = DateTime(_dateFilter!.end.year, _dateFilter!.end.month, _dateFilter!.end.day);
      all = all.where((e) {
        final d = parseAppDate(e.date) ?? DateTime.tryParse(e.date);
        if (d == null) return false;
        final dateOnly = DateTime(d.year, d.month, d.day);
        return !dateOnly.isBefore(start) && !dateOnly.isAfter(end);
      }).toList();
    }

    // Apply Search Query
    if (_query.trim().isEmpty) return all;
    return all
        .where((e) => matchesQuery(_query, [e.party, e.ref, e.date, e.status]))
        .toList();
  }

  Future<void> _openForm({PurchaseEntry? editing}) async {
    final res = _result;
    if (res == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PurchaseFormPage(
          channel: _channel,
          options: res.options,
          editing: editing,
          history: res.entries,
        ),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _delete(PurchaseEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete purchase?'),
        content: Text(
          'Delete ${e.ref.isEmpty ? 'this purchase' : e.ref} from ${e.party} '
          '(${_money(e.amount)})? Stock, party balance and any payment '
          'will be reversed.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await PurchaseEntryService.delete(_channel, e.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Purchase deleted')));
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errText(err, 'Could not delete purchase'))));
    }
  }

  void _showDetail(PurchaseEntry e) {
    final canDelete = _result?.canDelete ?? false;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => _PurchaseDetailSheet(
        entry: e,
        canDelete: canDelete,
        onEdit: () {
          Navigator.pop(ctx);
          _openForm(editing: e);
        },
        onDelete: () {
          Navigator.pop(ctx);
          _delete(e);
        },
      ),
    );
  }

  Color _statusFg(String s) {
    switch (s.toLowerCase()) {
      case 'paid':
        return AppColors.success;
      case 'partial':
        return AppColors.warning;
      default:
        return AppColors.danger;
    }
  }

  Color _statusBg(String s) {
    switch (s.toLowerCase()) {
      case 'paid':
        return AppColors.successLight;
      case 'partial':
        return AppColors.warningLight;
      default:
        return AppColors.dangerLight;
    }
  }

  Widget _summary(List<PurchaseEntry> list) {
    final total = list.fold<double>(0, (s, e) => s + e.amount);
    final kg = list.fold<double>(0, (s, e) => s + e.totalKg);
    final due = list.fold<double>(0, (s, e) => s + (e.balance > 0 ? e.balance : 0));
    Widget cell(String label, String value, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
              const SizedBox(height: 4),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
        );
    return AppCard(
      child: Row(
        children: [
          cell('Total purchases', _money(total), AppColors.textPrimary),
          cell('Weight', '${_qty(kg)} kg', AppColors.blue),
          cell('Payable', _money(due), due > 0 ? AppColors.danger : AppColors.success),
        ],
      ),
    );
  }

  Widget _tile(PurchaseEntry e) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        onTap: () => _showDetail(e),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    e.party.isEmpty ? '—' : e.party,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary),
                  ),
                ),
                StatusPill(label: e.status, fg: _statusFg(e.status), bg: _statusBg(e.status)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${e.ref.isEmpty ? 'No ref' : e.ref} · ${_showDate(e.date)}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _money(e.amount),
                    style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary),
                  ),
                ),
                Text('${_qty(e.totalKg)} kg',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                if (e.balance > 0.009) ...[
                  const SizedBox(width: 10),
                  Text('Due ${_money(e.balance)}',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.danger)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final list = _filtered;

    Widget body;
    if (_loading && res == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && res == null) {
      body = RefreshableList(
        onRefresh: _load,
        children: [
          EmptyState(
              icon: Icons.error_outline_rounded,
              message: _error!,
              hint: 'Pull down to try again'),
        ],
      );
    } else {
      body = RefreshableList(
        onRefresh: _load,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (_isAdmin) ...[
            // Constrained the width so it doesn't stretch across the screen
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: SegmentedControl<String>(
                  value: _scope,
                  onChanged: _changeScope,
                  options: const [
                    SegmentOption(value: 'retail', label: 'Retail'),
                    SegmentOption(value: 'wholesale', label: 'Wholesale'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _summary(list),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SearchField(
                  hint: 'Search ${_isWholesale ? 'vendor' : 'supplier'}, bill no or status',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                height: 48,
                width: 48,
                decoration: BoxDecoration(
                  color: _dateFilter != null ? AppColors.primary.withOpacity(0.1) : Colors.white,
                  border: Border.all(
                    color: _dateFilter != null ? AppColors.primary : AppColors.border,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: IconButton(
                  onPressed: _pickDateRange,
                  icon: Icon(
                    Icons.calendar_month_rounded,
                    color: _dateFilter != null ? AppColors.primary : AppColors.textMuted,
                  ),
                  tooltip: 'Filter by date',
                ),
              ),
            ],
          ),
          if (_dateFilter != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  InputChip(
                    label: Text(
                      '${_fmtDate(_dateFilter!.start)} - ${_fmtDate(_dateFilter!.end)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    onDeleted: _clearDateFilter,
                    deleteIcon: const Icon(Icons.close, size: 16),
                    backgroundColor: AppColors.primary.withOpacity(0.08),
                    side: BorderSide.none,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.local_shipping_outlined,
              message: 'No purchases found',
              hint: _dateFilter != null || _query.isNotEmpty
                  ? 'Try adjusting your filters'
                  : 'Tap “New purchase” to add one',
            )
          else
            for (final e in list) _tile(e),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isAdmin
            ? 'Purchases'
            : (_isWholesale ? 'Wholesale Purchases' : 'Retail Purchases')),
        actions: [
          if (_isWholesale)
            IconButton(
              tooltip: 'Cutting rates',
              icon: const Icon(Icons.content_cut_rounded),
              onPressed: () async {
                await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const CuttingRatesScreen()));
                if (mounted) _load();
              },
            ),
          if (_showDriverEntries)
            IconButton(
              tooltip: 'Driver entries',
              icon: Badge(
                isLabelVisible: _driverPending > 0,
                label: Text('$_driverPending'),
                child: const Icon(Icons.local_shipping_outlined),
              ),
              onPressed: _openDriverEntries,
            ),
          if (_showDriverEntries)
            IconButton(
              tooltip: 'Trip profit',
              icon: const Icon(Icons.insights_outlined),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DriverTripsScreen())),
            ),
          if (_showDriverEntries)
            IconButton(
              tooltip: 'Driver cash',
              icon: const Icon(Icons.payments_outlined),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DriverCashManageScreen())),
            ),
          // NOTE: "Driver deliveries" (storefront) action removed for wholesale accountant.
        ],
      ),
      body: body,
      floatingActionButton: res == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openForm(),
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New purchase'),
            ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// DETAIL SHEET
// ──────────────────────────────────────────────────────────────────
/// Bottom sheet to choose which document to share (memo or invoice).
Future<PurchaseDocType?> _pickDocType(BuildContext context) {
  return showModalBottomSheet<PurchaseDocType>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Share as',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_rounded),
            title: const Text('Memo'),
            subtitle: const Text('Short slip with weights and amounts'),
            onTap: () => Navigator.pop(ctx, PurchaseDocType.memo),
          ),
          ListTile(
            leading: const Icon(Icons.description_rounded),
            title: const Text('Invoice'),
            subtitle: const Text('Formal bill with S.No, payment status, signatures'),
            onTap: () => Navigator.pop(ctx, PurchaseDocType.invoice),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _PurchaseDetailSheet extends StatelessWidget {
  final PurchaseEntry entry;
  final bool canDelete;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _PurchaseDetailSheet({
    required this.entry,
    required this.canDelete,
    required this.onEdit,
    required this.onDelete,
  });

  Widget _kv(String k, String v, {Color? color, bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
                child: Text(k,
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
            Text(v,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color ?? AppColors.textPrimary)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = entry;
    // Sized to its content (no fixed 75% height) so there is no empty
    // space under the buttons; still scrolls if a bill has many lines.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(e.party, style: AppText.pageTitle),
          const SizedBox(height: 2),
          Text('${e.ref.isEmpty ? 'No ref' : e.ref} · ${_showDate(e.date)}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 14),
          const SectionLabel('Items'),
          const SizedBox(height: 6),
          for (final l in e.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.size.isEmpty
                              ? l.itemName
                              : '${l.itemName} (${_sizeLabel(l.size)})',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        Text(
                          '${l.birds > 0 ? '${_qty(l.birds)} birds · ' : ''}'
                          '${_qty(l.kg)} kg × ${_money(l.rate)}'
                          '${l.discount > 0 ? ' − ${_money(l.discount)}' : ''}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Text(_money(l.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          const Divider(height: 24),
          if (e.isWholesale) ...[
            if (e.wagesPerKg > 0)
              _kv('Wages', e.wagesBasis == 'kg' ? '${_money(e.wagesPerKg)} / kg' : _money(e.wagesPerKg)),
            if (e.expensesPerKg > 0)
              _kv('Expenses',
                  e.expensesBasis == 'kg' ? '${_money(e.expensesPerKg)} / kg' : _money(e.expensesPerKg)),
            if (e.tcsAmount > 0) _kv('TCS', _money(e.tcsAmount)),
            if (e.transportAmount > 0) _kv('Transport', _money(e.transportAmount)),
            for (final x in e.expenses)
              if (x.amount > 0) _kv(x.expense.isEmpty ? 'Expense' : x.expense, _money(x.amount)),
            if (e.vehicleNo.isNotEmpty) _kv('Vehicle', e.vehicleNo),
            if (e.branchName.isNotEmpty) _kv('Branch', e.branchName),
            if (e.driverName.isNotEmpty) _kv('Driver', e.driverName),
            if (e.farm.isNotEmpty) _kv('Farm', e.farm),
            if (e.supervisor.isNotEmpty) _kv('Supervisor', e.supervisor),
            if (e.fromKm > 0 || e.toKm > 0)
              _kv('KM (From → To)',
                  '${_qty(e.fromKm)} → ${_qty(e.toKm)} (${_qty(e.totalKm)} km)'),
            if (e.transportRate > 0) _kv('Rate / Km', _money(e.transportRate)),
            if (e.notes.isNotEmpty) _kv('Notes', e.notes),
            const Divider(height: 24),
          ],
          _kv('Total weight', '${_qty(e.totalKg)} kg'),
          _kv('Total amount', _money(e.amount), bold: true),
          _kv('Paid', _money(e.paid), color: AppColors.success),
          _kv('Balance', _money(e.balance),
              color: e.balance > 0.009 ? AppColors.danger : AppColors.success, bold: true),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                final type = await _pickDocType(context);
                if (type == null) return;
                try {
                  await PurchaseMemoService.share(entry, type: type);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(
                            'Could not share ${type.label.toLowerCase()}')));
                  }
                }
              },
              icon: const Icon(Icons.share_rounded, size: 18),
              label: const Text('Share memo / invoice'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit'),
                ),
              ),
              if (canDelete) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onDelete,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Delete'),
                  ),
                ),
              ],
            ],
          ),
        ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// FORM state helpers
// ──────────────────────────────────────────────────────────────────
class _LineCtl {
  final item = TextEditingController();
  final size = TextEditingController();
  final birds = TextEditingController();
  final kg = TextEditingController();
  final rate = TextEditingController(); // wholesale: "Paper Rate" (Rate Master)
  final cutting = TextEditingController(); // wholesale: Cutting Rate (overrides rate)
  // Wholesale weight fields. They mirror extra['loadWeight'] / ['emptyWeight'] / ['noOfTare'],
  // which stay the saved values (the weights popup writes them too).
  final load = TextEditingController();
  final empty = TextEditingController();
  final box = TextEditingController();
  final discount = TextEditingController();
  Map<String, dynamic> extra = {};

  String discountMode = 'amount';
  bool rateEdited = false;

  /// Set when this line's item was added with "+ Add New" (name as typed). The Kg / Pieces
  /// choice for it lives in extra['unit'] and goes to the server with the purchase.
  String? newItemName;

  _LineCtl();

  factory _LineCtl.from(PurchaseLine l) {
    String f(double v) => v == 0 ? '' : _qty(v);
    final c = _LineCtl();
    c.item.text = l.itemName;
    c.size.text = l.size;
    c.birds.text = f(l.birds);
    c.kg.text = f(l.kg);
    c.extra = Map<String, dynamic>.from(l.extra);
    c.syncWeightFields();
    // Saved `rate` is the EFFECTIVE rate. With a Cutting Rate the Paper Rate is
    // kept separately in rateMasterRate (same as the web edit form).
    final cut = asDouble(l.extra['cuttingRate']);
    if (cut > 0) {
      c.cutting.text = f(cut);
      c.rate.text = f(asDouble(l.extra['rateMasterRate'] ?? l.rate));
    } else {
      c.rate.text = f(l.rate);
    }

    final savedMode = l.extra['discountMode']?.toString() ?? 'amount';
    c.discountMode = savedMode == 'perKg' ? 'perKg' : 'amount';
    if (c.discountMode == 'perKg') {
      final raw = l.extra['discountRate'];
      c.discount.text = raw != null ? f(asDouble(raw)) : '';
    } else {
      c.discount.text = f(l.discount);
    }

    c.rateEdited = true;
    return c;
  }

  double get kgV => double.tryParse(kg.text.trim()) ?? 0;
  double get rateV => double.tryParse(rate.text.trim()) ?? 0;
  double get cuttingV => double.tryParse(cutting.text.trim()) ?? 0;

  /// Show the weights held in `extra` (after load, or after the weights popup) in the boxes.
  void syncWeightFields() {
    String f(dynamic v) {
      final d = asDouble(v);
      return d == 0 ? '' : (d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2));
    }

    load.text = f(extra['loadWeight']);
    empty.text = f(extra['emptyWeight']);
    box.text = f(extra['noOfTare']);
  }

  /// Rate used for the amount: the Cutting Rate if entered, else the Paper Rate.
  double get effRateV => cuttingV > 0 ? cuttingV : rateV;
  double get discV => double.tryParse(discount.text.trim()) ?? 0;
  double get birdsV => double.tryParse(birds.text.trim()) ?? 0;

  void dispose() {
    item.dispose();
    size.dispose();
    birds.dispose();
    kg.dispose();
    rate.dispose();
    cutting.dispose();
    load.dispose();
    empty.dispose();
    box.dispose();
    discount.dispose();
  }
}

class _ExpCtl {
  final name = TextEditingController();
  final amount = TextEditingController();
  // Set when this row came from a driver's expense entry (closed when the purchase is saved).
  String? driverExpenseId;
  String detail = '';
  double get amountV => double.tryParse(amount.text.trim()) ?? 0;
  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

// ──────────────────────────────────────────────────────────────────
// _SuggestField — searchable single-value picker (Item / Expense)
// ──────────────────────────────────────────────────────────────────
class _SuggestField extends StatefulWidget {
  final String label;
  final String initial;
  final List<String> options;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onAddNew;

  const _SuggestField({
    required this.label,
    required this.initial,
    required this.options,
    required this.onChanged,
    this.onAddNew,
  });

  @override
  State<_SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<_SuggestField> {
  late TextEditingController _controller;
  late FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
    _focusNode = FocusNode();
    _focusNode.addListener(_refreshOptionsOnFocus);
  }

  /// RawAutocomplete only rebuilds its option list when the TEXT changes, so tapping an empty
  /// field showed nothing and a just-added item never appeared. Nudge it on focus so the list
  /// is rebuilt from the current items.
  void _refreshOptionsOnFocus() {
    if (!_focusNode.hasFocus) return;
    final v = _controller.value;
    _controller.value = v.copyWith(text: '${v.text} ');
    _controller.value = v;
  }

  @override
  void didUpdateWidget(covariant _SuggestField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initial != widget.initial && !_focusNode.hasFocus) {
      _controller.text = widget.initial;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return RawAutocomplete<String>(
          textEditingController: _controller,
          focusNode: _focusNode,
          optionsBuilder: (v) {
            final seen = <String>{};
            final unique = <String>[];
            for (final o in widget.options) {
              final k = o.trim().toLowerCase();
              if (k.isEmpty || seen.contains(k)) continue;
              seen.add(k);
              unique.add(o);
            }

            final q = v.text.trim().toLowerCase();
            final List<String> filtered;
            if (q.isEmpty) {
              filtered = unique.toList();
            } else {
              filtered = unique
                  .where((o) => o.toLowerCase().contains(q))
                  .toList();
            }

            if (widget.onAddNew != null &&
                q.isNotEmpty &&
                !unique.any((o) => o.toLowerCase() == q)) {
              filtered.add('+ Add New: ${v.text.trim()}');
            }
            return filtered;
          },
          onSelected: (v) {
            if (v.startsWith('+ Add New: ')) {
              final newItem = v.replaceFirst('+ Add New: ', '');
              widget.onAddNew?.call(newItem);
              _controller.clear();
            } else {
              _controller.text = v;
              widget.onChanged(v);
            }
            _focusNode.unfocus();
          },
          fieldViewBuilder: (ctx, controller, focus, submit) => TextField(
            controller: controller,
            focusNode: focus,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: widget.label),
            onChanged: (val) {
              widget.onChanged(val);
            },
          ),
          optionsViewBuilder: (ctx, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                color: Colors.white,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: 220,
                    maxWidth: constraints.maxWidth,
                  ),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: options.length,
                    itemBuilder: (context, index) {
                      final option = options.elementAt(index);
                      final isAddNew = option.startsWith('+ Add New: ');
                      return InkWell(
                        onTap: () => onSelected(option),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: AppColors.border,
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: Text(
                            option,
                            style: TextStyle(
                              fontSize: 14,
                              color: isAddNew ? AppColors.primary : AppColors.textPrimary,
                              fontWeight: isAddNew ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// _DropdownWithAdd — single-value dropdown with "+ Add New …"
// ──────────────────────────────────────────────────────────────────
class _DropdownWithAdd extends StatefulWidget {
  final String label;
  final IconData icon;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _DropdownWithAdd({
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_DropdownWithAdd> createState() => _DropdownWithAddState();
}

class _DropdownWithAddState extends State<_DropdownWithAdd> {
  bool _isAdding = false;
  final _newValue = TextEditingController();

  @override
  void dispose() {
    _newValue.dispose();
    super.dispose();
  }

  void _commit() {
    final v = _newValue.text.trim();
    if (v.isEmpty) return;
    setState(() => _isAdding = false);
    widget.onChanged(v);
    _newValue.clear();
  }

  void _cancel() {
    setState(() => _isAdding = false);
    _newValue.clear();
  }

  @override
  Widget build(BuildContext context) {
    const labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: AppColors.textSecondary,
    );

    if (_isAdding) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(widget.icon, size: 12, color: AppColors.textSecondary),
              const SizedBox(width: 4),
              Text(widget.label.toUpperCase(), style: labelStyle),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _newValue,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Type new ${widget.label.toLowerCase()}',
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            onSubmitted: (_) => _commit(),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton(
                onPressed: _newValue.text.trim().isEmpty ? null : _commit,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: AppColors.primary,
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Save'),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: _cancel,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Cancel',
                    style: TextStyle(fontSize: 12, color: AppColors.danger)),
              ),
            ],
          ),
        ],
      );
    }

    // Dedupe options and ensure current value is present.
    final seen = <String>{};
    final opts = <String>[];
    for (final o in widget.options) {
      final k = o.trim().toLowerCase();
      if (k.isEmpty || seen.contains(k)) continue;
      seen.add(k);
      opts.add(o.trim());
    }
    final cur = widget.value.trim();
    if (cur.isNotEmpty && !seen.contains(cur.toLowerCase())) {
      opts.insert(0, cur);
    }

    const addNewValue = '__add_new__';
    final hasValue = cur.isNotEmpty;

    // Build items once so we can reuse.
    final items = <DropdownMenuItem<String>>[];
    for (final o in opts) {
      items.add(DropdownMenuItem<String>(
        value: o,
        child: Text(o, overflow: TextOverflow.ellipsis),
      ));
    }
    items.add(const DropdownMenuItem<String>(
      value: addNewValue,
      child: Text(
        '+ Add New',
        style: TextStyle(
          color: AppColors.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.icon, size: 12, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Text(widget.label.toUpperCase(), style: labelStyle),
          ],
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: hasValue ? cur : null,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding:
                EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          hint: Text(
            'Select ${widget.label.toLowerCase()}',
            style: const TextStyle(fontSize: 15, color: AppColors.textMuted),
          ),
          style: const TextStyle(
            fontSize: 15,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          items: items,
          onChanged: (v) {
            if (v == null) return;
            if (v == addNewValue) {
              setState(() => _isAdding = true);
              return;
            }
            widget.onChanged(v);
          },
        ),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// _MultiSelectWithAdd — chip field with searchable multi-select panel
// ──────────────────────────────────────────────────────────────────
class _MultiSelectWithAdd extends StatefulWidget {
  final String label;
  final IconData icon;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  const _MultiSelectWithAdd({
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_MultiSelectWithAdd> createState() => _MultiSelectWithAddState();
}

class _MultiSelectWithAddState extends State<_MultiSelectWithAdd> {
  bool _open = false;
  String _query = '';
  final _newValue = TextEditingController();

  @override
  void dispose() {
    _newValue.dispose();
    super.dispose();
  }

  void _toggle(String opt) {
    final selected = _splitMulti(widget.value);
    final next = selected.contains(opt)
        ? selected.where((x) => x != opt).toList()
        : [...selected, opt];
    widget.onChanged(next.join(', '));
  }

  void _commitNew() {
    final parts = _splitMulti(_newValue.text);
    if (parts.isEmpty) return;
    final selected = _splitMulti(widget.value);
    final merged = <String>{...selected, ...parts};
    widget.onChanged(merged.join(', '));
    _newValue.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final selected = _splitMulti(widget.value);

    // Build option list (deduped, includes already-selected values).
    final seen = <String>{};
    final opts = <String>[];
    for (final o in widget.options) {
      final k = o.trim().toLowerCase();
      if (k.isEmpty || seen.contains(k)) continue;
      seen.add(k);
      opts.add(o.trim());
    }
    for (final s in selected) {
      if (!seen.contains(s.toLowerCase())) {
        seen.add(s.toLowerCase());
        opts.insert(0, s);
      }
    }
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? opts
        : opts.where((o) => o.toLowerCase().contains(q)).toList();

    const labelStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: AppColors.textSecondary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(widget.icon, size: 12, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Text(widget.label.toUpperCase(), style: labelStyle),
            const Spacer(),
            if (selected.isNotEmpty)
              Text(
                '${selected.length} selected',
                style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary),
              ),
          ],
        ),
        const SizedBox(height: 6),

        // Trigger
        GestureDetector(
          onTap: () => setState(() => _open = !_open),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.bgPage,
              border: Border.all(
                color: _open ? AppColors.primary : AppColors.border,
                width: _open ? 1.6 : 1,
              ),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Expanded(
                  child: selected.isEmpty
                      ? Text(
                          'Select ${widget.label.toLowerCase()}',
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 15),
                        )
                      : Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: selected
                              .map((v) => _chip(v))
                              .toList(),
                        ),
                ),
                Icon(
                  _open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),

        // Popup panel
        if (_open) ...[
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                // Search header
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.search_rounded,
                          size: 16, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Search…',
                            hintStyle: TextStyle(fontSize: 13),
                          ),
                          style: const TextStyle(fontSize: 13),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                      if (selected.isNotEmpty)
                        TextButton(
                          onPressed: () => widget.onChanged(''),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text('Clear all',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.danger)),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // Options
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: filtered.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Text('No match',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.textMuted)),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final opt = filtered[i];
                            final checked = selected
                                .map((s) => s.toLowerCase())
                                .contains(opt.toLowerCase());
                            return InkWell(
                              onTap: () => _toggle(opt),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: checked
                                            ? AppColors.primary
                                            : Colors.white,
                                        border: Border.all(
                                            color: checked
                                                ? AppColors.primary
                                                : AppColors.border,
                                            width: checked ? 1 : 1.2),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: checked
                                          ? const Icon(Icons.check_rounded,
                                              size: 13, color: Colors.white)
                                          : null,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        opt,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: checked
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: checked
                                              ? AppColors.primary
                                              : AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const Divider(height: 1),

                // Add new
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: AppColors.bgPage,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: TextField(
                            controller: _newValue,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: 'Add new…',
                              hintStyle: TextStyle(fontSize: 12),
                              contentPadding:
                                  EdgeInsets.symmetric(vertical: 8),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _commitNew(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _newValue.text.trim().isEmpty
                            ? null
                            : _commitNew,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: AppColors.primary,
                          disabledBackgroundColor: AppColors.border,
                          textStyle: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _chip(String label) => Container(
        padding: const EdgeInsets.only(left: 9, right: 4, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary)),
            const SizedBox(width: 4),
            InkWell(
              onTap: () => _toggle(label),
              borderRadius: BorderRadius.circular(20),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close_rounded,
                    size: 12, color: AppColors.primary),
              ),
            ),
          ],
        ),
      );
}

class PurchaseFormPage extends StatefulWidget {
  final String channel;
  final PurchaseOptions options;
  final PurchaseEntry? editing;
  final List<PurchaseEntry> history;
  // Pre-fills a NEW wholesale purchase from a driver's entry (not an edit).
  final PurchaseEntry? prefill;
  final String? driverDraftId;
  // Driver expense entries to drop into Extra Expenses of a NEW wholesale purchase.
  final List<DriverExpense> driverExpenses;

  const PurchaseFormPage({
    super.key,
    required this.channel,
    required this.options,
    this.editing,
    this.history = const [],
    this.prefill,
    this.driverDraftId,
    this.driverExpenses = const [],
  });

  @override
  State<PurchaseFormPage> createState() => _PurchaseFormPageState();
}

class _PurchaseFormPageState extends State<PurchaseFormPage> {
  late final bool _ws = widget.channel == 'wholesale';
  PurchaseEntry? get _e => widget.editing;
  bool get _isEdit => _e != null;

  late String _dateIso;
  String _toIso = ''; // wholesale To Date
  String _party = '';
  final _ref = TextEditingController();
  final _paid = TextEditingController();
  final _wages = TextEditingController();
  final _expPerKg = TextEditingController();
  final _tcsAmount = TextEditingController();
  final _vehicle = TextEditingController();
  final _farm = TextEditingController();
  final _supervisor = TextEditingController();
  final _notes = TextEditingController();
  final _branchName = TextEditingController();
  final _driverName = TextEditingController();
  final _fromKm = TextEditingController();
  final _toKm = TextEditingController();
  final _totalKm = TextEditingController();
  final _transportRate = TextEditingController();
  final _transportAmount = TextEditingController();

  final List<_LineCtl> _lines = [];
  final List<_ExpCtl> _extras = [];
  String? _accountId;
  // Additional expenses are paid from their own account (not part of the bill's Paid amount).
  String? _expAccountId;
  // Net Amount / Paid are AUTO until typed; Reset goes back to the calculated value.
  final _netCtl = TextEditingController();
  final _amtCtl = TextEditingController();
  bool _netEdited = false;
  bool _amtEdited = false;
  String _autoFromKm = '';
  bool _roff = false;
  String _wagesBasis = 'kg';
  String _expensesBasis = 'kg';
  bool _saving = false;
  bool _shareAfterSave = false;
  PurchaseDocType _shareDocType = PurchaseDocType.memo;

  final Set<String> _farmOptions = {};
  final Set<String> _supervisorOptions = {};
  final Set<String> _branchOptions = {};
  final Set<String> _vehicleOptions = {};
  final Set<String> _driverOptions = {};

  final Map<String, List<_RateEntry>> _ratesByKey = {};

  /// Items added with "+ Add New" in this form that are not on the server yet (they are created
  /// when the purchase is saved). name -> unit. Kept so they show in every line's item dropdown.
  final Map<String, String> _pendingItems = {};

  List<String> get _itemNames {
    final names = widget.options.items.map((o) => o.name).toList();
    final have = names.map((n) => n.trim().toLowerCase()).toSet();
    for (final n in _pendingItems.keys) {
      if (!have.contains(n.trim().toLowerCase())) names.add(n);
    }
    return names;
  }

  String? _pendingUnit(String name) {
    final k = name.trim().toLowerCase();
    for (final e in _pendingItems.entries) {
      if (e.key.trim().toLowerCase() == k) return e.value;
    }
    return null;
  }

  static String _rateKey(String name, String size) =>
      '${name.trim().toLowerCase()}|${size.trim().toLowerCase()}';

  @override
  void initState() {
    super.initState();

    try {
      final dynamic opts = widget.options;
      if (opts.drivers != null) _driverOptions.addAll(List<String>.from(opts.drivers));
      if (opts.vehicles != null) _vehicleOptions.addAll(List<String>.from(opts.vehicles));
      if (opts.farms != null) _farmOptions.addAll(List<String>.from(opts.farms));
      if (opts.supervisors != null) _supervisorOptions.addAll(List<String>.from(opts.supervisors));
      if (opts.branches != null) _branchOptions.addAll(List<String>.from(opts.branches));
    } catch (_) {
      // Ignore if the fields don't exist in PurchaseOptions
    }

    for (final p in widget.history) {
      final farm = p.farm.trim();
      final sup = p.supervisor.trim();
      final br = p.branchName.trim();
      if (farm.isNotEmpty) _farmOptions.add(farm);
      if (sup.isNotEmpty) _supervisorOptions.add(sup);
      if (br.isNotEmpty) _branchOptions.add(br);
      for (final v in _splitMulti(p.vehicleNo)) _vehicleOptions.add(v);
      for (final d in _splitMulti(p.driverName)) _driverOptions.add(d);
    }

    final e = _e ?? widget.prefill;
    _dateIso = (e != null && parseAppDate(e.date) != null)
        ? _isoFromDate(parseAppDate(e.date)!)
        : _isoFromDate(DateTime.now());
    // Web rule: a new bill's To Date is the day after its From Date.
    _toIso = _nextDay(_dateIso);
    if (_ws && _e != null) {
      final from = parseAppDate(_e!.dateFrom);
      final to = parseAppDate(_e!.dateTo);
      if (from != null) _dateIso = _isoFromDate(from);
      _toIso = to != null ? _isoFromDate(to) : _dateIso;
    }
    if (e != null) {
      _party = e.party;
      _ref.text = e.ref;
      _paid.text = e.paid == 0 ? '' : _qty(e.paid);
      _wages.text = e.wagesPerKg == 0 ? '' : _qty(e.wagesPerKg);
      _expPerKg.text = e.expensesPerKg == 0 ? '' : _qty(e.expensesPerKg);
      _tcsAmount.text = e.tcsAmount == 0 ? '' : _qty(e.tcsAmount);
      _vehicle.text = e.vehicleNo;
      _farm.text = e.farm;
      _supervisor.text = e.supervisor;
      _notes.text = e.notes;
      _branchName.text = e.branchName;
      _driverName.text = e.driverName;
      _fromKm.text = e.fromKm == 0 ? '' : _qty(e.fromKm);
      _toKm.text = e.toKm == 0 ? '' : _qty(e.toKm);
      _totalKm.text = e.totalKm == 0 ? '' : _qty(e.totalKm);
      _transportRate.text = e.transportRate == 0 ? '' : _qty(e.transportRate);
      _transportAmount.text =
          e.transportAmount == 0 ? '' : _qty(e.transportAmount);
      _roff = e.roff;
      _wagesBasis = e.wagesBasis;
      _expensesBasis = e.expensesBasis;

      final farm = e.farm.trim();
      final sup = e.supervisor.trim();
      final br = e.branchName.trim();
      if (farm.isNotEmpty) _farmOptions.add(farm);
      if (sup.isNotEmpty) _supervisorOptions.add(sup);
      if (br.isNotEmpty) _branchOptions.add(br);
      for (final v in _splitMulti(e.vehicleNo)) _vehicleOptions.add(v);
      for (final d in _splitMulti(e.driverName)) _driverOptions.add(d);

      for (final l in e.lines) {
        _lines.add(_LineCtl.from(l));
      }
      for (final x in e.expenses) {
        final c = _ExpCtl();
        c.name.text = x.expense;
        c.amount.text = x.amount == 0 ? '' : _qty(x.amount);
        c.detail = x.detail;
        _extras.add(c);
      }
      final xacc = e.expensesAccountId;
      if (xacc.isNotEmpty && widget.options.accounts.any((a) => a.id == xacc)) {
        _expAccountId = xacc;
      }
      final acc = e.bankAccountId;
      if (acc != null && widget.options.accounts.any((a) => a.id == acc)) {
        _accountId = acc;
      }
    } else {
      _ref.text = widget.options.nextInvoice;
    }
    if (_lines.isEmpty) _lines.add(_LineCtl());

    _buildRateLookup();

    // Editing a saved bill: if its stored Net / Paid differ from what the items calculate
    // to (they were typed by hand), keep them as typed; otherwise they stay AUTO.
    if (_ws && _e != null) {
      final storedNet = _e!.lines.fold<double>(0, (t, l) => t + l.amount);
      if ((storedNet - _itemsTotal).abs() > 0.01) {
        _netEdited = true;
        _netCtl.text = storedNet == 0 ? '' : storedNet.toStringAsFixed(2);
      }
      if ((_e!.amount - _autoAmount).abs() > 0.01) {
        _amtEdited = true;
        _amtCtl.text = _e!.amount == 0 ? '' : _e!.amount.toStringAsFixed(2);
      }
    }

    // Driver entry: the driver gave no rates or bill number — fill them like a new entry.
    if (widget.prefill != null) {
      if (_ref.text.trim().isEmpty) _ref.text = widget.options.nextInvoice;
      for (final l in _lines) {
        if (l.rate.text.trim().isEmpty) {
          final r = _lookupRate(l.item.text, l.size.text);
          if (r != null) l.rate.text = _qty(r);
        }
        l.rateEdited = false;
      }
    }

    // Driver expenses become extra-expense rows (accountant can still edit or remove them).
    if (_ws && !_isEdit) {
      for (final x in widget.driverExpenses) {
        final c = _ExpCtl();
        c.name.text = x.head;
        c.amount.text = x.amount == 0 ? '' : _qty(x.amount);
        c.driverExpenseId = x.id;
        c.detail = [
          if (x.driverName.isNotEmpty) 'Driver: ${x.driverName}',
          if (x.vehicleNo.isNotEmpty) x.vehicleNo,
          if (x.notes.isNotEmpty) x.notes,
        ].join(' · ');
        _extras.add(c);
      }
    }
  }

  void _buildRateLookup() {
    for (final r in widget.options.rates) {
      final name = r.stockName.trim().toLowerCase();
      if (name.isEmpty || r.rate <= 0 || r.date.isEmpty) continue;
      final key = _rateKey(r.stockName, r.size);
      _ratesByKey.putIfAbsent(key, () => []).add(_RateEntry(r.rate, r.unit, r.date));
    }
    for (final list in _ratesByKey.values) {
      list.sort((a, b) => b.date.compareTo(a.date));
    }
  }

  double? _lookupRate(String itemName, String size) {
    final name = itemName.trim().toLowerCase();
    if (name.isEmpty) return null;
    final sz = size.trim().toLowerCase();

    List<_RateEntry>? bucket;

    if (sz.isNotEmpty) {
      final exact = _ratesByKey[_rateKey(name, sz)];
      if (exact != null && exact.isNotEmpty) bucket = exact;
    }
    bucket ??= _ratesByKey[_rateKey(name, '')];
    if (bucket == null || bucket.isEmpty) {
      final combined = <_RateEntry>[];
      for (final entry in _ratesByKey.entries) {
        if (entry.key.startsWith('$name|')) combined.addAll(entry.value);
      }
      if (combined.isEmpty) return null;
      combined.sort((a, b) => b.date.compareTo(a.date));
      bucket = combined;
    }

    if (_ws) {
      for (final r in bucket) {
        if (r.date.startsWith(_toIso)) return r.rate;
      }
      return null;
    }
    for (final r in bucket) {
      if (r.date.compareTo(_dateIso) <= 0) return r.rate;
    }
    return bucket.first.rate;
  }

  @override
  void dispose() {
    for (final c in [
      _ref, _paid, _wages, _expPerKg, _tcsAmount,
      _vehicle, _farm, _supervisor, _notes,
      _branchName, _driverName, _fromKm, _toKm, _totalKm, _transportRate,
      _transportAmount, _netCtl, _amtCtl,
    ]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    for (final x in _extras) {
      x.dispose();
    }
    super.dispose();
  }

  void _removeLine(int i) {
    final l = _lines[i];
    setState(() => _lines.removeAt(i));
    WidgetsBinding.instance.addPostFrameCallback((_) => l.dispose());
  }

  void _removeExtra(int i) {
    final x = _extras[i];
    setState(() => _extras.removeAt(i));
    WidgetsBinding.instance.addPostFrameCallback((_) => x.dispose());
  }

  double _lineDiscountAmount(_LineCtl l) {
    final val = l.discV;
    if (val <= 0) return 0;
    if (l.discountMode == 'perKg') {
      return val * l.kgV;
    }
    return val;
  }

  double _net(_LineCtl l) {
    final raw = l.kgV * l.effRateV - _lineDiscountAmount(l);
    final v = raw > 0 ? raw : 0.0;
    return (_ws && _roff) ? v.roundToDouble() : v;
  }

  double get _kgTotal => _lines.fold(0.0, (s, l) => s + l.kgV);
  double get _itemsTotal => _lines.fold(0.0, (s, l) => s + _net(l));
  double get _wagesV => double.tryParse(_wages.text.trim()) ?? 0;
  double get _expPerKgV => double.tryParse(_expPerKg.text.trim()) ?? 0;
  double get _tcsAmountV => double.tryParse(_tcsAmount.text.trim()) ?? 0;
  double get _wagesTotal => _wagesBasis == 'kg' ? _kgTotal * _wagesV : _wagesV;
  double get _expTotal =>
      _expensesBasis == 'kg' ? _kgTotal * _expPerKgV : _expPerKgV;
  double get _extrasTotal => _extras.fold(0.0, (s, x) => s + x.amountV);
  List<String> get _driverExpenseIds =>
      [for (final x in _extras) if (x.driverExpenseId != null) x.driverExpenseId!];
  // Same as the web: transport comes from (To KM − From KM) × Rate.
  double get _transportCalc => _totalKmAuto * (double.tryParse(_transportRate.text.trim()) ?? 0);

  /// Net Amount: auto = sum of the item amounts, unless typed by hand.
  double get _netV =>
      _netEdited ? (double.tryParse(_netCtl.text.trim()) ?? 0) : _itemsTotal;

  /// Auto "Paid" total. Additional expenses are NOT included (they have their own Exp Paid).
  double get _autoAmount => double.parse(
      (_netV + _wagesTotal + _expTotal + _transportCalc).toStringAsFixed(2));

  double get _grand => _ws
      ? (_amtEdited ? (double.tryParse(_amtCtl.text.trim()) ?? 0) : _autoAmount)
      : _itemsTotal;

  /// Mirrors the auto values into the Net / Paid boxes (called from build).
  void _syncAuto() {
    if (!_ws) return;
    String t(double v) => v > 0 ? v.toStringAsFixed(2) : '';
    if (!_netEdited && _netCtl.text != t(_itemsTotal)) _netCtl.text = t(_itemsTotal);
    if (!_amtEdited && _amtCtl.text != t(_autoAmount)) _amtCtl.text = t(_autoAmount);
  }

  Account? get _expAccount {
    for (final a in widget.options.accounts) {
      if (a.id == _expAccountId) return a;
    }
    return null;
  }

  double get _expPaid =>
      _expAccount == null ? 0 : double.parse(_extrasTotal.toStringAsFixed(2));

  // What the saved bill took from each account, so editing does not count it twice.
  double get _editMainDebit => _e == null
      ? 0
      : _e!.debitAmount -
          ((_e!.expensesAccountId.isNotEmpty && !_e!.expensesSeparate)
              ? _e!.expensesPaid
              : 0);

  double get _mainAvailable {
    final a = _account;
    if (a == null) return 0;
    return a.balance +
        ((_isEdit && _e!.bankAccountId == a.id) ? _editMainDebit : 0);
  }

  double get _expAvailable {
    final a = _expAccount;
    if (a == null) return 0;
    return a.balance +
        ((_isEdit && _e!.expensesAccountId == a.id) ? _e!.expensesPaid : 0);
  }

  bool get _isAccountant =>
      context.read<AuthProvider>().user?.role == 'wholesale_accountant';

  // Picking a vehicle fills From KM with that vehicle's previous To KM (its last odometer
  // reading). From KM is only replaced while empty or still holding a value filled in here.
  // History arrives newest-first.
  void _onVehicleChanged(String val) {
    _vehicle.text = val;
    final parts = _splitMulti(val);
    final first = parts.isEmpty ? '' : parts.first.toLowerCase();
    PurchaseEntry? match;
    if (first.isNotEmpty) {
      for (final p in widget.history) {
        if (p.toKm > 0 &&
            _splitMulti(p.vehicleNo).any((v) => v.toLowerCase() == first)) {
          match = p;
          break;
        }
      }
    }
    final cur = _fromKm.text.trim();
    final canAuto = cur.isEmpty || cur == _autoFromKm;
    if (match != null && canAuto) {
      _autoFromKm = _qty(match.toKm);
      _fromKm.text = _autoFromKm;
    } else if (first.isEmpty && canAuto) {
      _autoFromKm = '';
      _fromKm.text = '';
    }
  }

  // Picking a driver pre-fills the vehicle that driver last used (only when empty).
  void _onDriverChanged(String val) {
    _driverName.text = val;
    final parts = _splitMulti(val);
    if (parts.isEmpty || _vehicle.text.trim().isNotEmpty) return;
    final first = parts.first.toLowerCase();
    for (final p in widget.history) {
      if (_splitMulti(p.driverName).any((d) => d.toLowerCase() == first)) {
        final v = _splitMulti(p.vehicleNo);
        if (v.isNotEmpty) _vehicle.text = v.first;
        break;
      }
    }
  }
  double get _paidV => double.tryParse(_paid.text.trim()) ?? 0;

  double get _totalKmAuto {
    final from = double.tryParse(_fromKm.text.trim()) ?? 0;
    final to = double.tryParse(_toKm.text.trim()) ?? 0;
    return (to - from) > 0 ? (to - from) : 0;
  }

  double get _transportAmountAuto {
    final rate = double.tryParse(_transportRate.text.trim()) ?? 0;
    return _totalKmAuto * rate;
  }

  String get _retailStatus {
    final amount = _grand;
    if (amount > 0 && _paidV >= amount - 0.01) return 'Paid';
    if (_paidV > 0.01) return 'Partial';
    return 'Credit';
  }

  Account? get _account {
    for (final a in widget.options.accounts) {
      if (a.id == _accountId) return a;
    }
    return null;
  }

  Future<void> _pickDate() async {
    final initial = parseAppDate(_dateIso) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(DateTime.now()) ? DateTime.now() : initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('en', 'GB'),
    );
    if (picked == null) return;
    setState(() {
      _dateIso = _isoFromDate(picked);
      _toIso = _nextDay(_dateIso);
      _repriceNewBill();
    });
  }

  String _nextDay(String iso) {
    final d = parseAppDate(iso) ?? DateTime.now();
    return _isoFromDate(DateTime(d.year, d.month, d.day + 1));
  }

  /// Saved bills and hand-typed rates are left alone.
  void _repriceNewBill() {
    if (_isEdit) return;
    for (final l in _lines) {
      if (l.rateEdited || l.item.text.trim().isEmpty) continue;
      final r = _lookupRate(l.item.text, l.size.text);
      if (r != null || _ws) l.rate.text = r == null ? '' : _qty(r);
    }
  }

  Future<void> _pickToDate() async {
    final from = parseAppDate(_dateIso) ?? DateTime.now();
    final to = parseAppDate(_toIso) ?? from;
    final picked = await showDatePicker(
      context: context,
      initialDate: to.isBefore(from) ? from : to,
      firstDate: from,
      lastDate: DateTime(from.year + 1, from.month, from.day),
      locale: const Locale('en', 'GB'),
    );
    if (picked == null) return;
    setState(() {
      _toIso = _isoFromDate(picked);
      _repriceNewBill();
    });
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    if (_party.trim().isEmpty) {
      _toast('Select or type the ${_ws ? 'vendor' : 'supplier'}');
      return;
    }
    final valid = _lines.where((l) => l.item.text.trim().isNotEmpty).toList();
    if (valid.isEmpty) {
      _toast('Add at least one item');
      return;
    }
    // Retail cashier: Load Wt and Total Birds are required for every Kg item (same as web).
    if (!_ws && _isRetailCashier) {
      for (final l in valid) {
        if (_isPiece(l)) continue;
        if (!(asDouble(l.extra['loadWeight']) > 0)) {
          _toast('Enter the Load Wt for "${l.item.text.trim()}"');
          return;
        }
        if (!(l.birdsV > 0)) {
          _toast('Enter the Total Birds for "${l.item.text.trim()}"');
          return;
        }
      }
    }
    final amount = _grand;
    final account = _account;
    final debit = account == null ? 0.0 : (_ws ? amount : _paidV);
    if (_ws) {
      final xa = _expAccount;
      if (account != null && debit > _mainAvailable + 0.001) {
        _toast('Insufficient balance in "${account.name}". '
            'Available ${_money(_mainAvailable)}, required ${_money(debit)}.');
        return;
      }
      if (xa != null && _expPaid > _expAvailable + 0.001) {
        _toast('Insufficient balance in "${xa.name}" for additional expenses. '
            'Available ${_money(_expAvailable)}, required ${_money(_expPaid)}.');
        return;
      }
      if (account != null &&
          xa != null &&
          account.id == xa.id &&
          debit + _expPaid > _mainAvailable + 0.001) {
        _toast('Insufficient balance in "${account.name}". '
            'Available ${_money(_mainAvailable)}, required ${_money(debit + _expPaid)}.');
        return;
      }
    } else if (!_isEdit && account != null && debit > account.balance + 0.001) {
      _toast('Insufficient balance in "${account.name}". '
          'Available ${_money(account.balance)}, required ${_money(debit)}.');
      return;
    }

    final Map<String, dynamic> body;
    if (_ws) {
      body = {
        'date': _dateIso,
        'dateFrom': _dateIso,
        'dateTo': _toIso,
        'vendorName': _party.trim(),
        'billNo': _ref.text.trim(),
        'items': [
          for (final l in valid)
            {
              ...l.extra,
              'itemName': l.item.text.trim(),
              if (l.size.text.trim().isNotEmpty) 'size': l.size.text.trim(),
              'unit': _isPiece(l) ? 'piece' : 'kg',
              'noOfBirds': l.birdsV,
              'kgs': l.kgV,
              // Effective rate (Cutting Rate if entered, else Paper Rate) keeps totals correct.
              'rate': l.effRateV,
              'rateMasterRate': l.rateV,
              'cuttingRate': l.cuttingV,
              'discount': _lineDiscountAmount(l),
              'discountMode': l.discountMode,
              if (l.discountMode == 'perKg' && l.discV > 0)
                'discountRate': l.discV,
              'roff': _roff,
              'netAmount': _net(l),
              'avgWgt': (l.birdsV > 0 && l.kgV > 0) ? l.kgV / l.birdsV : 0,
            }
        ],
        'wagesPerKg': _wagesV,
        'wagesBasis': _wagesBasis,
        'expensesPerKg': _expPerKgV,
        'expensesBasis': _expensesBasis,
        'amount': amount,
        'totalNoOfTare': valid.fold<double>(
            0, (t, l) => t + asDouble(l.extra['noOfTare'])),
        'notes': _notes.text.trim(),
        'farm': _farm.text.trim(),
        'supervisor': _supervisor.text.trim(),
        'vehicleNo': _vehicle.text.trim(),
        'branchName': _branchName.text.trim(),
        'driverName': _driverName.text.trim(),
        'fromKm': double.tryParse(_fromKm.text.trim()) ?? 0,
        'toKm': double.tryParse(_toKm.text.trim()) ?? 0,
        'totalKm': _totalKm.text.trim().isNotEmpty
            ? (double.tryParse(_totalKm.text.trim()) ?? 0)
            : _totalKmAuto,
        'transportRate': double.tryParse(_transportRate.text.trim()) ?? 0,
        'transportAmount': _transportAmount.text.trim().isNotEmpty
            ? (double.tryParse(_transportAmount.text.trim()) ?? 0)
            : _transportAmountAuto,
        'tcsAmount': _tcsAmountV,
        'expenses': [
          for (final x in _extras)
            if (x.name.text.trim().isNotEmpty || x.amountV > 0)
              {'expense': x.name.text.trim(), 'detail': x.detail, 'amount': x.amountV}
        ],
        'paymentMethod': account?.type,
        'bankAccountId': account?.id,
        'expensesAccountId': _expAccount?.id ?? '',
        'expensesPaid': _expPaid,
        'expensesSeparate': true,
        'debitAmount': debit,
        if (widget.driverDraftId != null) 'driverDraftId': widget.driverDraftId,
        if (!_isEdit && _driverExpenseIds.isNotEmpty)
          'driverExpenseIds': _driverExpenseIds,
      };
    } else {
      final paid = _paidV;
      body = {
        'date': _dateIso,
        'supplier': _party.trim(),
        'invoice': _ref.text.trim(),
        'items': [
          for (final l in valid)
            {
              ...l.extra,
              'itemName': l.item.text.trim(),
              if (l.size.text.trim().isNotEmpty) 'size': l.size.text.trim(),
              'unit': _isPiece(l) ? 'piece' : 'kg',
              'noOfBirds': l.birdsV,
              'totalKg': l.kgV,
              if (l.rate.text.trim().isNotEmpty) 'ratePerKg': l.rateV,
              if (_lineDiscountAmount(l) > 0)
                'discount': _lineDiscountAmount(l),
              'discountMode': l.discountMode,
              if (l.discountMode == 'perKg' && l.discV > 0)
                'discountRate': l.discV,
              'amount': _net(l),
            }
        ],
        'amount': amount,
        'totalNoOfTare': valid.fold<double>(
            0, (t, l) => t + asDouble(l.extra['noOfTare'])),
        'paid': paid,
        'balance': amount - paid,
        'status': _retailStatus,
        'paymentMethod': account?.type,
        'bankAccountId': account?.id,
        'debitAmount': debit,
      };
    }
    body.removeWhere((_, v) => v == null);

    setState(() => _saving = true);
    try {
      if (_isEdit) {
        await PurchaseEntryService.update(widget.channel, _e!.id, body);
      } else {
        final created = await PurchaseEntryService.create(
          widget.channel,
          body,
          summary: '${_party.trim()} · ₹${amount.toStringAsFixed(2)}',
          // A purchase made from a driver's entry / driver expenses must be sent now.
          allowDraft: widget.driverDraftId == null && _driverExpenseIds.isEmpty,
        );
        if (created.queued) {
          if (!mounted) return;
          _toast('No internet: saved as a draft. It will be sent automatically.');
          Navigator.of(context).pop(true);
          return;
        }
        final invoice = created.invoice;
        if (_shareAfterSave) {
          try {
            await PurchaseMemoService.share(PurchaseEntry.fromJson({
              ...body,
              'channel': widget.channel,
              'party': _party.trim(),
              'ref': invoice.isNotEmpty ? invoice : _ref.text.trim(),
              if (_ws) 'paid': debit,
              if (_ws) 'balance': amount - debit,
            }), type: _shareDocType);
          } catch (_) {
            if (mounted) {
              _toast('Saved, but the ${_shareDocType.label.toLowerCase()} could not be shared');
            }
          }
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(_errText(err, 'Could not save purchase'));
    }
  }

  /// Load Wt / No of Box / Empty Box Wt typed by hand. Live Wt = Load − Empty (as on the web).
  void _onWeightField(_LineCtl l) {
    double d(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;
    void put(String k, double v) {
      if (v > 0) {
        l.extra[k] = v;
      } else {
        l.extra.remove(k);
      }
    }

    setState(() {
      put('loadWeight', d(l.load));
      put('emptyWeight', d(l.empty));
      put('noOfTare', d(l.box));
      // Typed by hand: the saved popup rows no longer match these totals.
      l.extra.remove('weighings');
      if (l.load.text.trim().isNotEmpty || l.empty.text.trim().isNotEmpty) {
        final live = d(l.load) - d(l.empty);
        l.kg.text =
            live > 0 ? _qty(double.parse(live.toStringAsFixed(2))) : '';
      }
    });
  }

  bool get _birdsPerBox =>
      context.read<AuthProvider>().user?.role == 'wholesale_accountant';

  bool get _isRetailCashier =>
      context.read<AuthProvider>().user?.role == 'retail_cashier';

  /// Retail purchase: bill-style Box | Load Wt weighing sheet (same as the web retail form).
  Future<void> _openRetailWeights(_LineCtl l) async {
    final res = await showBillWeighingSheet(
      context,
      carryBox: asDouble(l.extra['emptyWeight']),
      carryLoad: asDouble(l.extra['loadWeight']),
      carryBirds: l.birdsV,
      carryNoOfBox: asDouble(l.extra['noOfTare']),
      initialWeighings: l.extra['weighings'] is Map
          ? Map<String, dynamic>.from(l.extra['weighings'] as Map)
          : null,
    );
    if (res == null || !mounted) return;
    setState(() {
      if (res.weighings != null) {
        l.extra['weighings'] = res.weighings;
      } else {
        l.extra.remove('weighings');
      }
      void put(String k, double v) {
        if (v > 0) {
          l.extra[k] = v;
        } else {
          l.extra.remove(k);
        }
      }

      put('emptyWeight', res.box);
      put('loadWeight', res.load);
      put('noOfTare', res.noOfBox);
      if (res.load > 0 || res.box > 0) {
        final live = res.load - res.box;
        l.kg.text = live > 0 ? _qty(double.parse(live.toStringAsFixed(2))) : '';
      }
      // Total Birds is typed in the weighing sheet (the Birds field is hidden for the cashier).
      if (res.birds > 0) l.birds.text = _qty(res.birds);
      l.syncWeightFields();
    });
  }

  /// Tap-to-open summary of the retail weighing with the live totals + avg wt / bird.
  Widget _retailWeighCard(_LineCtl l) {
    String n(double v) => v == 0 ? '—' : _qty(double.parse(v.toStringAsFixed(2)));
    final load = asDouble(l.extra['loadWeight']);
    final empty = asDouble(l.extra['emptyWeight']);
    final boxes = asDouble(l.extra['noOfTare']);
    final birds = l.birdsV;
    final live = (load - empty) > 0 ? load - empty : 0.0;
    final avg = (birds > 0 && l.kgV > 0) ? l.kgV / birds : 0.0;
    final has = load > 0 || empty > 0 || boxes > 0 || birds > 0;
    final needs = _isRetailCashier && (load <= 0 || birds <= 0);
    Widget stat(String k, String v, {Color? c}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k,
                style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(v,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: c ?? AppColors.textPrimary)),
          ]),
        );
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openRetailWeights(l),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: has ? AppColors.primaryLight.withOpacity(0.6) : AppColors.bgPage,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: has ? AppColors.primaryIcon : AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.scale_rounded, size: 18, color: AppColors.indigo),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Weighing',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            ),
            Text(has ? 'Edit' : 'Open',
                style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary)),
            const Icon(Icons.chevron_right_rounded,
                size: 18, color: AppColors.primary),
          ]),
          if (has) ...[
            const SizedBox(height: 10),
            Row(children: [
              stat('Load', n(load)),
              stat('Empty', n(empty)),
              stat('Live', n(live), c: AppColors.indigo),
              stat('Boxes', n(boxes)),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              stat('Total birds', n(birds)),
              stat('Avg wt / bird',
                  avg > 0 ? '${avg.toStringAsFixed(3)} kg' : '—',
                  c: AppColors.indigo),
              const Spacer(),
              const Spacer(),
            ]),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  needs
                      ? 'Required: enter each weighing as Box | Load Wt and the Total Birds.'
                      : 'Enter each weighing as Box | Load Wt, like the paper bill.',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: needs ? AppColors.danger : AppColors.textMuted)),
            ),
        ]),
      ),
    );
  }

  Future<void> _openWeights(_LineCtl l) async {
    if (!_ws) {
      await _openRetailWeights(l);
      return;
    }
    final res = await showTareWeightsSheet(
      context,
      birdsPerBox: _birdsPerBox,
      carryBox: asDouble(l.extra['emptyWeight']),
      carryLoad: asDouble(l.extra['loadWeight']),
      carryBirds: _birdsPerBox ? l.birdsV : 0,
      carryNoOfBox: asDouble(l.extra['noOfTare']),
      initialWeighings: l.extra['weighings'] is Map
          ? Map<String, dynamic>.from(l.extra['weighings'] as Map)
          : null,
    );
    if (res == null || !mounted) return;
    setState(() {
      if (res.weighings != null) {
        l.extra['weighings'] = res.weighings;
      } else {
        l.extra.remove('weighings');
      }
      void put(String k, double v) {
        if (v > 0) {
          l.extra[k] = v;
        } else {
          l.extra.remove(k);
        }
      }

      put('emptyWeight', res.box);
      put('loadWeight', res.load);
      put('noOfTare', res.noOfBox);
      if (res.load > 0 || res.box > 0) {
        final live = res.load - res.box;
        l.kg.text = live > 0 ? _qty(live) : '';
      }
      if (_birdsPerBox) l.birds.text = res.birds > 0 ? _qty(res.birds) : '';
      l.syncWeightFields();
    });
  }

  Widget _numField(TextEditingController c, String label, {String? prefix}) =>
      TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label, prefixText: prefix),
        onChanged: (_) => setState(() {}),
      );

  Widget _sizeDropdown(_LineCtl l) {
    return DropdownButtonFormField<String>(
      value: _normalizeSize(l.size.text),
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Size (optional)'),
      items: const [
        DropdownMenuItem<String>(value: '', child: Text('—')),
        DropdownMenuItem<String>(value: 'BIG', child: Text('Big')),
        DropdownMenuItem<String>(value: 'SMALL', child: Text('Small')),
      ],
      onChanged: (v) => setState(() {
        l.size.text = v ?? '';
        if (l.rateEdited) return;
        final r = _lookupRate(l.item.text, l.size.text);
        if (r != null || _ws) l.rate.text = r == null ? '' : _qty(r);
      }),
    );
  }

  bool _isPiece(_LineCtl l) => l.extra['unit'] == 'piece';

  /// Switch a line between Kg and Piece (same as the web Kg / Pc toggle).
  /// Pieces have no load / box weights, so those are cleared.
  void _setUnit(_LineCtl l, String unit) {
    if ((unit == 'piece') == _isPiece(l)) return;
    setState(() {
      l.extra['unit'] = unit;
      if (unit == 'piece') {
        l.extra.remove('loadWeight');
        l.extra.remove('emptyWeight');
        l.extra.remove('noOfTare');
        l.extra.remove('weighings');
        l.syncWeightFields();
      }
      if (l.newItemName != null) _pendingItems[l.newItemName!] = unit;
    });
  }

  Widget _unitToggle(_LineCtl l) {
    Widget btn(String unit, String label) {
      final active = (unit == 'piece') == _isPiece(l);
      return GestureDetector(
        onTap: () => _setUnit(l, unit),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: active ? AppColors.primary : AppColors.textMuted,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.bgPage,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [btn('kg', 'Kg'), btn('piece', 'Pc')],
      ),
    );
  }

  Widget _discountToggle(_LineCtl l) {
    final perUnitLabel = l.extra['unit'] == 'piece' ? '₹/pc' : '₹/kg';
    Widget btn(String mode, String label) {
      final active = l.discountMode == mode;
      return GestureDetector(
        onTap: () => setState(() => l.discountMode = mode),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: active ? AppColors.primary : AppColors.textMuted,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.bgPage,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn('amount', '₹'),
          btn('perKg', perUnitLabel),
        ],
      ),
    );
  }

  /// "+ Add New: x" on an item field: ask whether the item is bought by Kg or by Pieces (like the
  /// web's inline add-item box). The stock item and the typed rate are saved on the server when
  /// the purchase is saved.
  Future<void> _addNewItem(_LineCtl l, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    var unit = 'kg';
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 4, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Add new item',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(clean,
                  style: const TextStyle(
                      fontSize: 14, color: AppColors.textSecondary)),
              const SizedBox(height: 16),
              const Text('Unit',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 6),
              SegmentedControl<String>(
                value: unit,
                onChanged: (v) => setSheet(() => unit = v),
                options: const [
                  SegmentOption(value: 'kg', label: 'Kg'),
                  SegmentOption(value: 'piece', label: 'Pieces'),
                ],
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, unit),
                    child: const Text('Add item'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (picked == null) {
      // Cancelled: don't keep the half-typed name in the field.
      setState(() => l.item.text = '');
      return;
    }
    setState(() {
      l.item.text = clean;
      l.newItemName = clean;
      l.extra['unit'] = picked;
      _pendingItems[clean] = picked;
      l.rateEdited = true; // keep whatever rate the user types
    });
    _toast('New item "$clean" will be added when you save');
  }

  // ── Charges card stack: Wages · Expenses · TCS  ⇄  Additional Expenses (like the web) ──
  // The card behind peeks out above the front one; tap it to bring it forward.
  String _chargeCard = 'extra';

  Widget _chargeStack() {
    final chargesFront = _chargeCard == 'charges';
    final chargesTotal = _wagesTotal + _expTotal + _tcsAmountV;

    Widget head(IconData icon, String title, String value, {bool front = true}) =>
        Row(children: [
          Icon(icon, size: 17, color: front ? AppColors.indigo : AppColors.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title,
                style: TextStyle(
                    fontSize: front ? 13 : 12.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .2,
                    color: front ? AppColors.textPrimary : AppColors.textSecondary)),
          ),
          Text(value,
              style: TextStyle(
                  fontSize: front ? 14 : 13,
                  fontWeight: FontWeight.w800,
                  color: front ? AppColors.indigo : AppColors.textSecondary)),
        ]);

    final chargesTitle = 'WAGES · EXPENSES · TCS';
    final extraTitle = 'ADDITIONAL EXPENSES';
    final chargesVal = chargesTotal > 0 ? _money(chargesTotal) : '—';
    final extraVal = _extrasTotal > 0 ? _money(_extrasTotal) : '—';

    final backStrip = Positioned(
      top: 0,
      left: 14,
      right: 14,
      height: 50,
      child: GestureDetector(
        onTap: () =>
            setState(() => _chargeCard = chargesFront ? 'extra' : 'charges'),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          decoration: BoxDecoration(
            color: chargesFront ? AppColors.amberLight : AppColors.indigoLight,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            border: Border.all(color: AppColors.border),
          ),
          child: chargesFront
              ? head(Icons.receipt_long_rounded, extraTitle, extraVal, front: false)
              : head(Icons.account_balance_wallet_rounded, chargesTitle, chargesVal,
                  front: false),
        ),
      ),
    );

    final frontCard = Padding(
      padding: const EdgeInsets.only(top: 34),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.07),
                blurRadius: 14,
                offset: const Offset(0, 5)),
          ],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Column(
            key: ValueKey(_chargeCard),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              chargesFront
                  ? head(Icons.account_balance_wallet_rounded, chargesTitle, chargesVal)
                  : head(Icons.receipt_long_rounded, extraTitle, extraVal),
              const SizedBox(height: 12),
              if (chargesFront) ..._chargesBody() else ..._extraBody(),
            ],
          ),
        ),
      ),
    );

    // back strip first, front card painted on top of it
    return Stack(children: [backStrip, frontCard]);
  }

  List<Widget> _chargesBody() => [
                  Row(children: [
                    Expanded(
                      child: _numField(
                        _wages,
                        _wagesBasis == 'kg' ? 'Wages (₹/kg)' : 'Wages (₹)',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _numField(
                        _expPerKg,
                        _expensesBasis == 'kg'
                            ? 'Expenses (₹/kg)'
                            : 'Expenses (₹)',
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  _numField(_tcsAmount, 'TCS Amount (₹)'),
      ];

  List<Widget> _extraBody() => [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Paid from their own account',
                            style: TextStyle(
                                fontSize: 11.5, color: AppColors.textMuted)),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _extras.add(_ExpCtl())),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          textStyle: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('+ Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_extras.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          vertical: 14, horizontal: 12),
                      decoration: BoxDecoration(
                        color: AppColors.bgPage,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'No extra expenses added.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textMuted),
                      ),
                    )
                  else
                    for (var i = 0; i < _extras.length; i++)
                      Padding(
                        key: ObjectKey(_extras[i]),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(children: [
                          Expanded(
                            flex: 3,
                            child: _SuggestField(
                              label: 'Expense',
                              initial: _extras[i].name.text,
                              options: EXPENSE_PRESETS,
                              onChanged: (v) => setState(
                                  () => _extras[i].name.text = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                              flex: 2,
                              child: _numField(_extras[i].amount, '₹')),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded,
                                size: 20, color: AppColors.danger),
                            onPressed: () => _removeExtra(i),
                          ),
                        ]),
                      ),

                  // Additional expenses are paid from their own account; "Exp Paid" is just their total.
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String?>(
                    value: _expAccountId,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'Exp paid from account'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('No account (record only)')),
                      for (final a in widget.options.accounts)
                        DropdownMenuItem<String?>(
                          value: a.id,
                          child: Text(a.displayLabel,
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _expAccountId = v),
                  ),
                  if (_expAccount != null) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: Text(
                          'Available: ${_money(_expAvailable)}',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _expPaid > _expAvailable + 0.001
                                  ? AppColors.danger
                                  : AppColors.success),
                        ),
                      ),
                      Text('Exp Paid: ${_money(_expPaid)}',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ]),
                    if (_expPaid > _expAvailable + 0.001)
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Text('Insufficient balance',
                            style: TextStyle(
                                fontSize: 11.5, color: AppColors.danger)),
                      ),
                  ],
      ];

  Widget _lineCard(int i) {
    final l = _lines[i];
    final isPiece = l.extra['unit'] == 'piece';
    final perUnitLabel = isPiece ? '₹/pc' : '₹/kg';
    final discountLabel =
        l.discountMode == 'perKg' ? 'Discount ($perUnitLabel)' : 'Discount (₹)';

    final paperRate = TextField(
      controller: l.rate,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: 'Paper Rate ($perUnitLabel)'),
      onChanged: (_) => setState(() => l.rateEdited = true),
    );
    final cuttingRate = TextField(
      controller: l.cutting,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Cutting Rate ($perUnitLabel)',
        helperText: 'Used instead of Paper Rate',
        helperMaxLines: 2,
      ),
      onChanged: (_) => setState(() {}),
    );
    final discountField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('Discount',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary)),
          const SizedBox(width: 8),
          _discountToggle(l),
        ]),
        const SizedBox(height: 6),
        TextField(
          controller: l.discount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: discountLabel),
          onChanged: (_) => setState(() {}),
        ),
        if (l.discountMode == 'perKg' && l.discV > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 2),
            child: Text('= ${_money(_lineDiscountAmount(l))}',
                style:
                    const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ),
      ],
    );
    // Amount strip: always at the bottom of the card, so the result of the line is easy to spot.
    final amountStrip = Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        const Text('Amount',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary)),
        if (l.discountMode == 'perKg' && l.discV > 0) ...[
          const SizedBox(width: 8),
          Text('(after ${_money(_lineDiscountAmount(l))} discount)',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
        ],
        const Spacer(),
        Text(_money(_net(l)),
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.primaryDark)),
      ]),
    );

    return Padding(
      key: ObjectKey(l),
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.indigoLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('Item ${i + 1}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: AppColors.indigo)),
                ),
                const SizedBox(width: 10),
                _unitToggle(l),
                const Spacer(),
                if (!isPiece)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Weighing & Load',
                    icon: const Icon(Icons.scale_rounded,
                        size: 20, color: AppColors.indigo),
                    onPressed: () => _openWeights(l),
                  ),
                if (_lines.length > 1)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded,
                        size: 20, color: AppColors.danger),
                    onPressed: () => _removeLine(i),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            _SuggestField(
              label: 'Item',
              initial: l.item.text,
              options: _itemNames,
              onChanged: (v) {
                setState(() {
                  l.item.text = v;
                  if (l.newItemName != null &&
                      v.trim().toLowerCase() != l.newItemName!.toLowerCase()) {
                    l.newItemName = null;
                    l.extra.remove('unit');
                  }
                  final pu = _pendingUnit(v);
                  if (pu != null) l.extra['unit'] = pu;
                  final trimmed = v.trim().toLowerCase();
                  final matched = _itemNames.any(
                    (o) => o.trim().toLowerCase() == trimmed,
                  );
                  if (!matched) return;
                  l.rateEdited = false;
                  final r = _lookupRate(v, l.size.text);
                  if (r != null || _ws) l.rate.text = r == null ? '' : _qty(r);
                });
              },
              onAddNew: (v) => _addNewItem(l, v),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _sizeDropdown(l)),
              const SizedBox(width: 10),
              Expanded(child: _numField(l.birds, 'No of Birds')),
            ]),
            const SizedBox(height: 10),
            if (isPiece) ...[
              Row(children: [
                Expanded(child: _numField(l.kg, 'Pieces (pc)')),
                const SizedBox(width: 10),
                Expanded(child: paperRate),
              ]),
            ] else ...[
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: l.load,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Load Wt (kg)'),
                    onChanged: (_) => _onWeightField(l),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: l.box,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'No of Box'),
                    onChanged: (_) => _onWeightField(l),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: l.empty,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'Empty Box Wt (kg)'),
                    onChanged: (_) => _onWeightField(l),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: _numField(l.kg, 'Live Wt (kg)')),
              ]),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: paperRate),
                const SizedBox(width: 10),
                Expanded(child: cuttingRate),
              ]),
            ],
            if (isPiece) ...[
              const SizedBox(height: 10),
              cuttingRate,
            ],
            const SizedBox(height: 10),
            discountField,
            amountStrip,
          ],
        ),
      ),
    );
  }

  // ── Weighing & Load: one button above the items (like the web), picks the item first ──
  Future<void> _openWeightsPicker() async {
    final kg = <int>[
      for (var i = 0; i < _lines.length; i++)
        if (_lines[i].extra['unit'] != 'piece') i
    ];
    if (kg.isEmpty) {
      _toast('Weighing is only for Kg items. Switch an item to Kg first.');
      return;
    }
    if (kg.length == 1) {
      await _openWeights(_lines[kg.first]);
      return;
    }
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Weighing & Load — which item?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
          for (final i in kg)
            ListTile(
              leading: const Icon(Icons.scale_rounded, color: AppColors.indigo),
              title: Text(
                  'Item ${i + 1}${_lines[i].item.text.trim().isEmpty ? '' : ' · ${_lines[i].item.text.trim()}'}'),
              subtitle: Text(
                  'Load ${_qty(asDouble(_lines[i].extra['loadWeight']))} kg · '
                  'Box ${_qty(asDouble(_lines[i].extra['noOfTare']))}'),
              onTap: () => Navigator.pop(ctx, i),
            ),
        ]),
      ),
    );
    if (picked != null && mounted) await _openWeights(_lines[picked]);
  }

  Widget _itemsHeader() {
    Widget pill(IconData icon, String label, VoidCallback onTap,
            {bool filled = false}) =>
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: filled ? AppColors.primary : AppColors.indigoLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon,
                  size: 16, color: filled ? Colors.white : AppColors.indigo),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: filled ? Colors.white : AppColors.indigo)),
            ]),
          ),
        );
    return Row(children: [
      const Expanded(child: SectionLabel('Items')),
      pill(Icons.scale_rounded, 'Weighing & Load', _openWeightsPicker),
      const SizedBox(width: 8),
      pill(Icons.add_rounded, 'Add item',
          () => setState(() => _lines.add(_LineCtl())),
          filled: true),
    ]);
  }

  /// Net Amount / Paid box: grey "AUTO" until typed, then a Reset link (same as the web).
  Widget _autoAmountField({
    required TextEditingController controller,
    required String label,
    required bool edited,
    required VoidCallback onTyped,
    required VoidCallback onReset,
  }) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: edited
            ? TextButton.icon(
                onPressed: onReset,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('Reset'),
                style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.textMuted),
              )
            : const Padding(
                padding: EdgeInsets.only(right: 12),
                child: Center(
                  widthFactor: 1,
                  child: Text('AUTO',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary)),
                ),
              ),
      ),
      onChanged: (_) => onTyped(),
    );
  }

  /// Total Birds / Kg / Box and the averages (same strip as the web items section).
  Widget _statsBar() {
    double sum(String k) =>
        _lines.fold(0.0, (t, l) => t + asDouble(l.extra[k]));
    final birds = _lines.fold(0.0, (t, l) => t + l.birdsV);
    final boxes = sum('noOfTare');
    final empty = sum('emptyWeight');
    final load = sum('loadWeight');
    String avg(double a, double b) => b > 0 && a > 0 ? (a / b).toStringAsFixed(3) : '—';
    Widget chip(String k, String v) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: AppColors.bgPage, borderRadius: BorderRadius.circular(8)),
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
      chip('Total Kg', _kgTotal.toStringAsFixed(2)),
      chip('Total Box', _qty(boxes)),
      chip('Avg Empty / Box', boxes > 0 ? '${avg(empty, boxes)} kg' : '—'),
      chip('Avg Load / Box', boxes > 0 ? '${avg(load, boxes)} kg' : '—'),
      chip('Avg Wt', birds > 0 ? '${avg(_kgTotal, birds)} kg' : '—'),
    ]);
  }

  Widget _totalRow(String k, String v, {bool bold = false, Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(
                      fontSize: bold ? 15 : 13,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                      color: AppColors.textSecondary))),
          Text(v,
              style: TextStyle(
                  fontSize: bold ? 17 : 13,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: color ?? AppColors.textPrimary)),
        ]),
      );

  // ──────────────────────────────────────────────────────────────────
  // RETAIL LAYOUT (cashier-friendly)
  // ──────────────────────────────────────────────────────────────────
  Widget _buildRetailScaffold() {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit purchase' : 'New retail purchase'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _retailHeaderCard(),
          const SizedBox(height: 18),
          const SectionLabel('Items'),
          const SizedBox(height: 8),
          for (var i = 0; i < _lines.length; i++) _retailLineCard(i),
          OutlinedButton.icon(
            onPressed: () => setState(() => _lines.add(_LineCtl())),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add item'),
          ),
          const SizedBox(height: 18),
          const SectionLabel('Payment'),
          const SizedBox(height: 8),
          _retailPaymentCard(),
          const SizedBox(height: 18),
          const SectionLabel('Summary'),
          const SizedBox(height: 8),
          _retailSummaryCard(),
        ],
      ),
      bottomNavigationBar: _retailSaveBar(),
    );
  }

  // ── Header: date + invoice on one row, supplier below ──
  Widget _retailHeaderCard() {
    return AppCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(10),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Date',
                      isDense: true,
                      suffixIcon:
                          Icon(Icons.calendar_today_rounded, size: 16),
                    ),
                    child: Text(
                      _showDate(_dateIso),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _ref,
                  decoration: const InputDecoration(
                      labelText: 'Invoice no', isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SuggestField(
            label: 'Supplier',
            initial: _party,
            options: widget.options.suppliers,
            onChanged: (v) => _party = v,
          ),
        ],
      ),
    );
  }

  // ── Item card: header strip, big fields, amount strip ──
  Widget _retailLineCard(int i) {
    final l = _lines[i];
    final perUnitLabel = l.extra['unit'] == 'piece' ? '₹/pc' : '₹/kg';
    final discountLabel =
        l.discountMode == 'perKg' ? 'Disc ($perUnitLabel)' : 'Disc (₹)';

    return Padding(
      key: ObjectKey(l),
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'ITEM',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  _unitToggle(l),
                  const Spacer(),
                  if (_lines.length > 1)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeLine(i),
                      icon: const Icon(Icons.close_rounded,
                          size: 18, color: AppColors.danger),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                children: [
                  _SuggestField(
                    label: 'Item name',
                    initial: l.item.text,
                    options: _itemNames,
                    onChanged: (v) {
                      setState(() {
                        l.item.text = v;
                        if (l.newItemName != null &&
                            v.trim().toLowerCase() != l.newItemName!.toLowerCase()) {
                          l.newItemName = null;
                          l.extra.remove('unit');
                        }
                        final pu = _pendingUnit(v);
                        if (pu != null) l.extra['unit'] = pu;
                        final trimmed = v.trim().toLowerCase();
                        final matched = _itemNames.any(
                          (o) => o.trim().toLowerCase() == trimmed,
                        );
                        if (!matched) return;
                        l.rateEdited = false;
                        final r = _lookupRate(v, l.size.text);
                        if (r != null || _ws) l.rate.text = r == null ? '' : _qty(r);
                      });
                    },
                    onAddNew: (v) => _addNewItem(l, v),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _sizeDropdown(l)),
                    // Retail cashier enters Total Birds in the Weighing section (as on web).
                    if (!_isRetailCashier) ...[
                      const SizedBox(width: 10),
                      Expanded(child: _numField(l.birds, 'Birds')),
                    ],
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        flex: 3,
                        child: _numField(l.kg,
                            _isPiece(l) ? 'Pieces (pc)' : 'Weight (kg)')),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: TextField(
                        controller: l.rate,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                            labelText: 'Rate ($perUnitLabel)'),
                        onChanged: (_) =>
                            setState(() => l.rateEdited = true),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  if (!_isPiece(l)) ...[
                    _retailWeighCard(l),
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: l.discount,
                        keyboardType:
                            const TextInputType.numberWithOptions(
                                decimal: true),
                        decoration:
                            InputDecoration(labelText: discountLabel),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _discountToggle(l),
                  ]),
                ],
              ),
            ),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.06),
                borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(15)),
                border:
                    const Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  const Text(
                    'Line amount',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary),
                  ),
                  const Spacer(),
                  Text(
                    _money(_net(l)),
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Payment card: account + paid with a "Full" quick button ──
  Widget _retailPaymentCard() {
    final accounts = widget.options.accounts;
    final balance = _grand - _paidV;
    final isPaid = _grand > 0 && _paidV >= _grand - 0.01;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String?>(
            value: _accountId,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Paid from account', isDense: true),
            items: [
              const DropdownMenuItem<String?>(
                  value: null, child: Text('None (on credit)')),
              for (final a in accounts)
                DropdownMenuItem<String?>(
                  value: a.id,
                  child: Text('${a.displayLabel} — ${_money(a.balance)}',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child:
                      _numField(_paid, 'Amount paid', prefix: '₹ ')),
              const SizedBox(width: 10),
              if (_grand > 0)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _paid.text = _qty(_grand)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 14),
                  ),
                  child: const Text('Full',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          if (_grand > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                isPaid ? 'Fully paid' : 'Balance ${_money(balance)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isPaid ? AppColors.success : AppColors.warning,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Summary card ──
  Widget _retailSummaryCard() {
    final balance = _grand - _paidV;
    return AppCard(
      color: AppColors.primaryLight,
      child: Column(
        children: [
          _totalRow('Total weight', '${_qty(_kgTotal)} kg'),
          _totalRow('Items total', _money(_itemsTotal)),
          const Divider(height: 18),
          _totalRow('Total amount', _money(_grand), bold: true),
          _totalRow('Paid', _money(_paidV), color: AppColors.success),
          _totalRow(
            'Balance',
            _money(balance),
            bold: true,
            color: balance > 0.009
                ? AppColors.danger
                : AppColors.success,
          ),
          _totalRow('Status', _retailStatus),
        ],
      ),
    );
  }

  // Web parity: option to send the memo or invoice (PDF) right after saving.
  Widget _shareMemoRow() {
    if (_isEdit) return const SizedBox.shrink();
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _shareAfterSave,
            onChanged: (v) => setState(() => _shareAfterSave = v ?? false),
            title: const Text('Share after saving (WhatsApp / PDF)',
                style: TextStyle(fontSize: 13)),
          ),
          if (_shareAfterSave)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<PurchaseDocType>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                        value: PurchaseDocType.memo, label: Text('Memo')),
                    ButtonSegment(
                        value: PurchaseDocType.invoice, label: Text('Invoice')),
                  ],
                  selected: {_shareDocType},
                  onSelectionChanged: (v) =>
                      setState(() => _shareDocType = v.first),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _retailSaveBar() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [_shareMemoRow(), _retailSaveBarCore()],
      );

  // ── Sticky save bar with the live total ──
  Widget _retailSaveBarCore() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total',
                    style: TextStyle(
                        fontSize: 11, color: AppColors.textMuted)),
                Text(
                  _money(_grand),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(50),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text(_isEdit ? 'Save changes' : 'Save purchase'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ws) return _buildRetailScaffold();
    _syncAuto();

    final accounts = widget.options.accounts;
    final partyLabel = _ws ? 'Vendor' : 'Supplier';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit
            ? 'Edit purchase'
            : 'New ${_ws ? 'wholesale' : 'retail'} purchase'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          AppCard(
            child: Column(
              children: [
                TextField(
                  controller: _ref,
                  decoration: InputDecoration(
                      labelText: _ws ? 'Bill no' : 'Invoice no'),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _pickDate,
                  child: InputDecorator(
                    decoration: InputDecoration(
                        labelText: _ws ? 'From date' : 'Date',
                        suffixIcon: const Icon(Icons.calendar_today_rounded,
                            size: 18)),
                    child: Text(_showDate(_dateIso)),
                  ),
                ),
                if (_ws) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _pickToDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                          labelText: 'To date (Paper rate date)',
                          suffixIcon: Icon(Icons.event_rounded, size: 18)),
                      child: Text(_showDate(_toIso)),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _SuggestField(
                  label: partyLabel,
                  initial: _party,
                  options: widget.options.suppliers,
                  onChanged: (v) => _party = v,
                ),
                if (_ws)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Round off item amounts',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    value: _roff,
                    activeColor: AppColors.primary,
                    onChanged: (v) => setState(() {
                      _roff = v;
                      _netEdited = false;
                      _amtEdited = false;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _itemsHeader(),
          const SizedBox(height: 10),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          const SizedBox(height: 2),
          _statsBar(),
          if (_ws) ...[
            const SizedBox(height: 16),
            const SectionLabel('Charges & details'),
            const SizedBox(height: 8),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionHeader(
                    icon: Icons.local_shipping_rounded,
                    title: 'FARM / TRANSPORT DETAILS',
                    color: Color(0xFF6366F1),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _DropdownWithAdd(
                          label: 'Farm',
                          icon: Icons.agriculture_rounded,
                          value: _farm.text,
                          options: _farmOptions.toList()..sort(),
                          onChanged: (v) => setState(() => _farm.text = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DropdownWithAdd(
                          label: 'Branch',
                          icon: Icons.storefront_rounded,
                          value: _branchName.text,
                          options: _branchOptions.toList()..sort(),
                          onChanged: (v) =>
                              setState(() => _branchName.text = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _DropdownWithAdd(
                          label: 'Supervisor',
                          icon: Icons.badge_rounded,
                          value: _supervisor.text,
                          options: _supervisorOptions.toList()..sort(),
                          onChanged: (v) =>
                              setState(() => _supervisor.text = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DropdownWithAdd(
                          label: 'Vehicle No',
                          icon: Icons.directions_car_rounded,
                          value: _vehicle.text,
                          options: _vehicleOptions.toList()..sort(),
                          onChanged: (v) =>
                              setState(() => _onVehicleChanged(v)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  _DropdownWithAdd(
                    label: 'Driver Name',
                    icon: Icons.person_outline_rounded,
                    value: _driverName.text,
                    options: _driverOptions.toList()..sort(),
                    onChanged: (v) => setState(() => _onDriverChanged(v)),
                  ),
                  const SizedBox(height: 12),

                  Row(children: [
                    Expanded(child: _numField(_fromKm, 'From KM')),
                    const SizedBox(width: 8),
                    Expanded(child: _numField(_toKm, 'To KM')),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _totalKm,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Total KM',
                          hintText: _totalKmAuto > 0
                              ? _totalKmAuto.toStringAsFixed(0)
                              : null,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),

                  Row(children: [
                    Expanded(
                        child: _numField(_transportRate, 'Rate (₹/Km)')),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _transportAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Transport Amount (₹)',
                          hintText: _transportAmountAuto > 0
                              ? _transportAmountAuto.toStringAsFixed(2)
                              : null,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ]),

                  if (_totalKmAuto > 0 || _transportAmountAuto > 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_totalKmAuto > 0)
                          _HintPill(
                            icon: Icons.straighten_rounded,
                            text:
                                'Auto Total: ${_totalKmAuto.toStringAsFixed(0)} km',
                          ),
                        if (_transportAmountAuto > 0)
                          _HintPill(
                            icon: Icons.currency_rupee_rounded,
                            text:
                                'Auto Transport: ${_money(_transportAmountAuto)}',
                          ),
                      ],
                    ),
                  ],

                  const _SoftDivider(),

                  const _SoftDivider(),
                  _chargeStack(),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          const SectionLabel('Payment'),
          const SizedBox(height: 8),
          AppCard(
            child: Column(
              children: [
                if (_ws) ...[
                  _autoAmountField(
                    controller: _netCtl,
                    label: 'Net Amount (₹)',
                    edited: _netEdited,
                    onTyped: () => setState(() => _netEdited = true),
                    onReset: () => setState(() => _netEdited = false),
                  ),
                  const SizedBox(height: 12),
                  _autoAmountField(
                    controller: _amtCtl,
                    label: 'Paid (₹)',
                    edited: _amtEdited,
                    onTyped: () => setState(() => _amtEdited = true),
                    onReset: () => setState(() => _amtEdited = false),
                  ),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<String?>(
                  value: _accountId,
                  isExpanded: true,
                  decoration: InputDecoration(
                      labelText:
                          _ws ? 'Pay from account' : 'Paid from account'),
                  items: [
                    const DropdownMenuItem<String?>(
                        value: null, child: Text('None (on credit)')),
                    for (final a in accounts)
                      DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text(
                            '${a.displayLabel} — ${_money(a.balance)}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
                if (_ws && _account != null) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _grand > _mainAvailable + 0.001
                          ? 'Available: ${_money(_mainAvailable)} — insufficient, short by ${_money(_grand - _mainAvailable)}'
                          : 'Available: ${_money(_mainAvailable)}',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: _grand > _mainAvailable + 0.001
                              ? AppColors.danger
                              : AppColors.success),
                    ),
                  ),
                ],
                if (_ws) ...[
                  const SizedBox(height: 14),
                  const _SectionHeader(
                    icon: Icons.notes_rounded,
                    title: 'NOTES',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _notes,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      hintText: 'Any additional notes…',
                    ),
                  ),
                ],
                if (!_ws) ...[
                  const SizedBox(height: 12),
                  _numField(_paid, 'Amount paid', prefix: '₹ '),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            color: AppColors.primaryLight,
            child: Column(
              children: [
                _totalRow('Total weight', '${_qty(_kgTotal)} kg'),
                _totalRow('Items total', _money(_itemsTotal)),
                if (_ws && _wagesTotal > 0)
                  _totalRow('Wages', _money(_wagesTotal)),
                if (_ws && _expTotal > 0)
                  _totalRow('Expenses', _money(_expTotal)),
                if (_ws && _transportCalc > 0)
                  _totalRow('Transport', _money(_transportCalc)),
                if (_ws && _extrasTotal > 0)
                  _totalRow('Extra expenses (paid separately)',
                      _money(_extrasTotal)),
                if (_ws && _tcsAmountV > 0)
                  _totalRow('TCS', _money(_tcsAmountV)),
                const Divider(height: 18),
                _totalRow('Total amount', _money(_grand), bold: true),
                if (_ws && _account != null)
                  _totalRow(
                      'Debited from ${_account!.name}', _money(_grand),
                      color: AppColors.danger),
                if (_ws && _expAccount != null && _expPaid > 0)
                  _totalRow('Expenses paid from ${_expAccount!.name}',
                      _money(_expPaid),
                      color: AppColors.danger),
                if (!_ws) ...[
                  _totalRow('Paid', _money(_paidV),
                      color: AppColors.success),
                  _totalRow('Balance', _money(_grand - _paidV),
                      bold: true,
                      color: (_grand - _paidV) > 0.009
                          ? AppColors.danger
                          : AppColors.success),
                  _totalRow('Status', _retailStatus),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [_shareMemoRow(), SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size.fromHeight(50),
            ),
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Text(_isEdit ? 'Save changes' : 'Save purchase'),
          ),
        ),
      )],
      ),
    );
  }
}