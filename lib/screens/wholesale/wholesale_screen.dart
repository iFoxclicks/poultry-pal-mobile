import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/wholesale_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/driver_sale_service.dart';
import '../../services/push_notification_service.dart';
import '../../services/wholesale_doc_service.dart';
import '../../services/wholesale_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../purchase/driver_sale_entries_screen.dart';
import 'customer_rates_screen.dart';
import 'wholesale_forms.dart';

String _money(double v) {
  final hasFraction = (v - v.roundToDouble()).abs() > 0.004;
  return NumberFormat.currency(
          locale: 'en_IN', symbol: '₹', decimalDigits: hasFraction ? 2 : 0)
      .format(v);
}

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

String _showDate(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  return d == null ? raw : _fmtDate(d);
}

String _errText(Object e, String fallback) => e is ApiException ? e.message : fallback;

/// Wholesale sales for both roles:
///  * retail cashier  -> items from Group Master per customer + slot
///  * wholesale accountant -> bill no + bird type lines (birds / weights / rate)
///  * admin -> toggle between the two
class WholesaleScreen extends StatefulWidget {
  const WholesaleScreen({super.key});

  @override
  State<WholesaleScreen> createState() => _WholesaleScreenState();
}

class _WholesaleScreenState extends State<WholesaleScreen> {
  WholesaleListResult? _result;
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  String _scope = 'accountant'; // admin only
  String _query = '';
  DateTimeRange? _dateFilter;
  final Set<String> _expandedBills = {};

  bool get _isAdmin => context.read<AuthProvider>().user?.isAdmin ?? false;
  String get _mode => _isAdmin
      ? _scope
      : (context.read<AuthProvider>().user?.isCashier == true ? 'cashier' : 'accountant');
  bool get _isCashier => _mode == 'cashier';

  @override
  void initState() {
    super.initState();
    PushNotificationService.messageTick.addListener(_loadDriverCount);
    _load();
  }

  @override
  void dispose() {
    PushNotificationService.messageTick.removeListener(_loadDriverCount);
    super.dispose();
  }

  // ── Driver deliveries (filled in by drivers, for the wholesale accountant) ──
  int _driverPending = 0;

  // Wholesale accountant (and admin in the accountant view) only — not the retail cashier.
  bool get _showDriverDeliveries => !_isCashier;

  Future<void> _loadDriverCount() async {
    if (!_showDriverDeliveries) return;
    try {
      final l = await DriverSaleService.loadForReview(status: 'pending');
      if (mounted) setState(() => _driverPending = l.length);
    } catch (_) {}
  }

  Future<void> _openDriverDeliveries() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const DriverSaleEntriesScreen(),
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
      final res = await WholesaleService.load(mode: _isAdmin ? _scope : null);
      if (mounted && id == _requestId) setState(() => _result = res);
    } catch (e) {
      if (mounted && id == _requestId) {
        setState(() => _error = _errText(e, 'Could not load wholesale sales'));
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
    final picked = await showDialog<DateTimeRange>(
      context: context,
      builder: (ctx) => CustomDateRangePicker(
        initialDateRange: _dateFilter,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
      ),
    );
    if (picked != null) setState(() => _dateFilter = picked);
  }

  List<WholesaleEntry> get _filtered {
    var all = _result?.entries ?? const <WholesaleEntry>[];
    if (_dateFilter != null) {
      final s = DateTime(_dateFilter!.start.year, _dateFilter!.start.month, _dateFilter!.start.day);
      final e = DateTime(_dateFilter!.end.year, _dateFilter!.end.month, _dateFilter!.end.day);
      all = all.where((x) {
        final d = parseAppDate(x.date) ?? DateTime.tryParse(x.date);
        if (d == null) return false;
        final o = DateTime(d.year, d.month, d.day);
        return !o.isBefore(s) && !o.isAfter(e);
      }).toList();
    }
    if (_query.trim().isEmpty) return all;
    return all
        .where((x) => matchesQuery(_query, [x.party, x.invoice, x.billNo, x.date, x.status]))
        .toList();
  }

  Future<void> _openRates() async {
    final result = _result;
    if (result == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => CustomerRatesScreen(
            mode: _mode, customers: result.options.customers)));
    if (saved == true && mounted) _load();
  }

  Future<void> _openForm({WholesaleEntry? editing}) async {
    final res = _result;
    if (res == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _isCashier
          ? WholesaleCashierFormPage(
              mode: _mode, options: res.options, editing: editing)
          : WholesaleAccountantFormPage(
              mode: _mode,
              options: res.options,
              history: res.entries,
              editing: editing),
    ));
    if (saved == true) _load();
  }

  Future<void> _delete(WholesaleEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete sale?'),
        content: Text('Delete ${e.invoice.isEmpty ? 'this sale' : e.invoice} for ${e.party} '
            '(${_money(e.amount)})? Stock, party balance and any payment will be reversed.'),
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
      await WholesaleService.delete(_mode, e.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sale deleted')));
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errText(err, 'Could not delete sale'))));
    }
  }

  /// The one size sold on a bill; empty when none or mixed.
  String _billSize(_BillGroup g) {
    final sizes = <String>{
      for (final e in g.rows)
        for (final li in (e.raw['lineItems'] as List? ?? const []))
          (li['size'] ?? '').toString().trim().toUpperCase()
    }..removeWhere((z) => z.isEmpty || z == 'STANDARD');
    return sizes.length == 1 ? sizes.first : '';
  }

  /// Other bills with the same date and size (same rule as the web).
  List<_BillGroup> _mergeCandidates(_BillGroup g) {
    final size = _billSize(g);
    if (g.billNo == '—' || size.isEmpty) return const [];
    final parts = g.billNo.split(',').map((p) => p.trim()).toSet();
    return _groupByBill(_result?.entries ?? const <WholesaleEntry>[])
        .where((o) =>
            o.billNo != '—' &&
            o.billNo != g.billNo &&
            !o.billNo.split(',').any((p) => parts.contains(p.trim())) &&
            o.date == g.date &&
            _billSize(o) == size)
        .toList();
  }

  Future<void> _merge(String billNo, String target) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Merge bills?'),
        content: Text(
            'Bill $billNo and Bill $target will become one bill. Original birds, load and mortality are added together.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Merge')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await WholesaleService.mergeBills(_mode, target, billNo);
      if (!mounted) return;
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errText(err, 'Could not merge bills'))));
    }
  }

  /// Mortality belongs to the whole bill (all customers on that Bill No), not one customer.
  Future<void> _mortality(String billNo, double curBirds, double curKg) async {
    final birds = TextEditingController(text: curBirds > 0 ? _qty(curBirds) : '');
    final kg = TextEditingController(text: curKg > 0 ? _qty(curKg) : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mortality · Bill $billNo (whole bill)'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: birds,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Dead birds'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: kg,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Dead weight (kg)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final warning = await WholesaleService.setMortality(
          _mode, billNo, asDouble(birds.text), asDouble(kg.text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(warning ?? 'Mortality updated for Bill $billNo')));
      _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_errText(err, 'Could not update mortality'))));
    }
  }

  Future<void> _share(WholesaleEntry e) async {
    final type = await showModalBottomSheet<WsDocType>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.receipt_long_rounded),
            title: const Text('Memo'),
            subtitle: const Text('Short slip with weights and amounts'),
            onTap: () => Navigator.pop(ctx, WsDocType.memo),
          ),
          ListTile(
            leading: const Icon(Icons.description_rounded),
            title: const Text('Invoice'),
            subtitle: const Text('Formal bill with S.No, payment status, signatures'),
            onTap: () => Navigator.pop(ctx, WsDocType.invoice),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (type == null) return;
    try {
      await WholesaleDocService.share(e, type: type);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not create the document')));
    }
  }

  void _showDetail(WholesaleEntry e) {
    final canDelete = _result?.canDelete ?? false;
    Widget kv(String k, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(k, style: const TextStyle(color: AppColors.textMuted, fontSize: 13))),
            Text(v,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color ?? AppColors.textPrimary)),
          ]),
        );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: ListView(
            padding: const EdgeInsets.all(20),
            shrinkWrap: true,
            children: [
              Text(e.party.isEmpty ? '—' : e.party,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('${e.ref} · ${_showDate(e.date)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const Divider(height: 24),
              if (e.typeLines.isNotEmpty)
                for (final l in e.typeLines)
                  kv(l.label, '${_qty(l.birds)} birds · ${_qty(l.netWeight)} kg × ${_qty(l.rate)} = ${_money(l.amount)}')
              else if (e.groupItems.isNotEmpty)
                for (final g in e.groupItems)
                  kv(g.itemName, '${_qty(g.qty)}${g.rate > 0 ? ' @ ${_qty(g.rate)}' : ''}'),
              if (e.typeLines.isNotEmpty || e.groupItems.isNotEmpty) const Divider(height: 24),
              if (e.dcNo.isNotEmpty) kv('DC No', e.dcNo),
              if (!e.isCashierBill && e.birds > 0) kv('Birds', _qty(e.birds)),
              kv('Weight', '${_qty(e.kg)} kg'),
              kv('Amount', _money(e.amount), bold: true),
              kv('Paid', _money(e.paid)),
              kv('Balance', _money(e.outstanding),
                  color: e.outstanding > 0.009 ? AppColors.danger : AppColors.success, bold: true),
              if (e.dueDate.isNotEmpty) kv('Due date', _showDate(e.dueDate)),
              if (e.rateAdjust != 0) kv('Rate +/-', _qty(e.rateAdjust)),
              if (!e.isCashierBill && e.billNo.isNotEmpty) ...[
                const Divider(height: 24),
                kv('Original birds / load',
                    '${_qty(e.originalBirds)} / ${_qty(e.originalLoadWeight)} kg'),
                kv('Mortality', '${_qty(e.mortality)} birds · ${_qty(e.mortalityWeight)} kg'),
                kv('Balance birds / kg', '${_qty(e.balanceQty)} / ${_qty(e.balanceKg)}'),
                kv('Loss % (before / after mortality)',
                    '${e.beforeLossPct.toStringAsFixed(2)} / ${e.afterLossPct.toStringAsFixed(2)}'),
              ],
              if (e.remarks.isNotEmpty) kv('Remarks', e.remarks),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.share_rounded, size: 18),
                  label: const Text('Share'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _share(e);
                  },
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openForm(editing: e);
                  },
                ),
                if (!e.isCashierBill && e.billNo.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.heart_broken_outlined, size: 18),
                    label: const Text('Bill mortality'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _mortality(e.billNo, e.mortality, e.mortalityWeight);
                    },
                  ),
                if (canDelete)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline_rounded,
                        size: 18, color: AppColors.danger),
                    label: const Text('Delete', style: TextStyle(color: AppColors.danger)),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _delete(e);
                    },
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Color _fg(String s) => s.toLowerCase() == 'paid'
      ? AppColors.success
      : s.toLowerCase() == 'partial'
          ? AppColors.warning
          : AppColors.danger;
  Color _bg(String s) => s.toLowerCase() == 'paid'
      ? AppColors.successLight
      : s.toLowerCase() == 'partial'
          ? AppColors.warningLight
          : AppColors.dangerLight;

  Widget _summary(List<WholesaleEntry> list) {
    final total = list.fold<double>(0, (s, e) => s + e.amount);
    final kg = list.fold<double>(0, (s, e) => s + e.kg);
    final due = list.fold<double>(0, (s, e) => s + (e.outstanding > 0 ? e.outstanding : 0));
    Widget cell(String label, String value, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
            ),
          ]),
        );
    return AppCard(
      child: Row(children: [
        cell('Total sales', _money(total), AppColors.textPrimary),
        const SizedBox(width: 8),
        cell('Weight', '${_qty(kg)} kg', AppColors.blue),
        const SizedBox(width: 8),
        cell('Receivable', _money(due), due > 0 ? AppColors.danger : AppColors.success),
      ]),
    );
  }

  /// Accountant bills grouped by Bill No, like the web "Wholesale Sales" table.
  List<_BillGroup> _groupByBill(List<WholesaleEntry> list) {
    final map = <String, List<WholesaleEntry>>{};
    for (final e in list) {
      final k = e.billNo.trim().isEmpty ? '—' : e.billNo.trim();
      map.putIfAbsent(k, () => []).add(e);
    }
    final groups = map.entries.map((m) => _BillGroup(m.key, m.value)).toList();
    groups.sort((a, b) {
      final x = int.tryParse(a.billNo), y = int.tryParse(b.billNo);
      if (x != null && y != null) return y.compareTo(x);
      return b.billNo.compareTo(a.billNo);
    });
    return groups;
  }

  // ── Mobile layout helpers ───────────────────────────────────────────────

  /// Label above value. Always sits inside an Expanded so rows split evenly.
  Widget _metric(String label, String value,
      {Color? color, bool bold = true, String? sub}) {
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
        const SizedBox(height: 3),
        Text(value,
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                color: color ?? AppColors.textPrimary)),
        if (sub != null) ...[
          const SizedBox(height: 1),
          Text(sub, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
        ],
      ]),
    );
  }

  /// Soft grey rounded panel that groups a few metric rows.
  Widget _panel(List<Widget> rows) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.bgPage,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i != rows.length - 1) const SizedBox(height: 12),
          ],
        ]),
      );

  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
              fontSize: 10,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted),
        ),
      );

  /// Small rounded tag used for quick facts (birds / kg / rate).
  Widget _chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.bgPage,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary)),
      );

  /// One customer line inside an expanded bill — compact list row.
  Widget _customerRow(WholesaleEntry e) {
    final due = e.outstanding > 0.009;
    final avg = e.birds > 0 ? (e.kg / e.birds).toStringAsFixed(3) : '—';
    return InkWell(
      onTap: () => _showDetail(e),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _bg(e.status), shape: BoxShape.circle),
            child: Text(
              e.party.isNotEmpty ? e.party[0].toUpperCase() : '?',
              style: TextStyle(color: _fg(e.status), fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.party.isEmpty ? '—' : e.party,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _chip('${_qty(e.birds)} birds'),
                _chip('${_qty(e.kg)} kg'),
                _chip('₹${_qty(e.rate)}/kg'),
              ]),
              const SizedBox(height: 8),
              Text(
                'DC ${e.dcNo.isEmpty ? '—' : e.dcNo}  ·  Load ${_qty(e.loadWeight)}  ·  '
                'Empty ${_qty(e.emptyWeight)}  ·  Avg ${avg}  ·  Paid ${_money(e.paid)}',
                style: const TextStyle(fontSize: 11, height: 1.4, color: AppColors.textMuted),
              ),
              if (due)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Outstanding ${_money(e.outstanding)}',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.danger)),
                ),
              if (e.remarks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(e.remarks,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: AppColors.textMuted)),
                ),
            ]),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_money(e.amount),
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary)),
            const SizedBox(height: 4),
            StatusPill(label: e.status, fg: _fg(e.status), bg: _bg(e.status)),
          ]),
        ]),
      ),
    );
  }

  Widget _billGroupCard(_BillGroup g) {
    final open = _expandedBills.contains(g.billNo);
    final hasMortality = g.mortalityBirds > 0 || g.mortalityKg > 0;
    final billDue =
        g.rows.fold<double>(0, (s, e) => s + (e.outstanding > 0 ? e.outstanding : 0));
    final hasDue = billDue > 0.009;
    final names = g.rows
        .map((e) => e.party.trim())
        .where((n) => n.isNotEmpty)
        .toSet()
        .toList();
    final namesText = names.isEmpty
        ? ''
        : names.take(2).join(', ') + (names.length > 2 ? ' +${names.length - 2}' : '');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: () => setState(() {
              open ? _expandedBills.remove(g.billNo) : _expandedBills.add(g.billNo);
            }),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.receipt_long_rounded,
                        size: 20, color: AppColors.primaryDark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Bill ${g.billNo}',
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(
                          '${_showDate(g.date)} · ${g.customerCount} customer${g.customerCount == 1 ? '' : 's'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      if (namesText.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(namesText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textSecondary)),
                      ],
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(_money(g.totalAmount),
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary)),
                    const SizedBox(height: 4),
                    StatusPill(
                      label: hasDue ? 'Due ${_money(billDue)}' : 'All paid',
                      fg: hasDue ? AppColors.danger : AppColors.success,
                      bg: hasDue ? AppColors.dangerLight : AppColors.successLight,
                    ),
                  ]),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more_rounded, color: AppColors.textMuted),
                  ),
                ]),
                const SizedBox(height: 12),
                _panel([
                  Row(children: [
                    _metric('Birds', _qty(g.totalBirds)),
                    _metric('Weight kg', _qty(g.totalKg)),
                    _metric('Balance kg', _qty(g.balanceKg)),
                    _metric('Wt loss %', '${g.beforePct.toStringAsFixed(2)}%',
                        sub: hasMortality ? 'after ${g.afterPct.toStringAsFixed(2)}%' : null),
                  ]),
                ]),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: !open
                ? const SizedBox(width: double.infinity)
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: _sectionLabel('Load & mortality')),
                          if (g.billNo != '—')
                            TextButton.icon(
                              icon: const Icon(Icons.heart_broken_outlined, size: 16),
                              label: const Text('Mortality (whole bill)',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () =>
                                  _mortality(g.billNo, g.mortalityBirds, g.mortalityKg),
                            ),
                        ]),
                        _panel([
                          Row(children: [
                            _metric('Original birds', _qty(g.originalBirds)),
                            _metric('Original load', '${_qty(g.originalLoadKg)} kg'),
                          ]),
                          Row(children: [
                            _metric('Balance birds', _qty(g.balanceBirds)),
                            _metric('Mortality',
                                '${_qty(g.mortalityBirds)} birds · ${_qty(g.mortalityKg)} kg'),
                          ]),
                        ]),
                      ]),
                    ),
                    for (final o in _mergeCandidates(g))
                      TextButton.icon(
                        icon: const Icon(Icons.merge_rounded, size: 16),
                        label: Text('Merge with Bill ${o.billNo}'),
                        onPressed: () => _merge(g.billNo, o.billNo),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _sectionLabel('Customers (${g.rows.length})'),
                        Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: Column(children: [
                              for (var i = 0; i < g.rows.length; i++) ...[
                                if (i > 0) const Divider(height: 1, color: AppColors.border),
                                _customerRow(g.rows[i]),
                              ],
                            ]),
                          ),
                        ),
                      ]),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Text('Tap a customer for details, edit, share or mortality',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    ),
                  ]),
          ),
        ]),
      ),
    );
  }

  Widget _tile(WholesaleEntry e) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        onTap: () => _showDetail(e),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(e.party.isEmpty ? '—' : e.party,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ),
            StatusPill(label: e.status, fg: _fg(e.status), bg: _bg(e.status)),
          ]),
          const SizedBox(height: 4),
          Text('${e.ref.isEmpty ? 'No ref' : e.ref} · ${_showDate(e.date)}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text(_money(e.amount),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            ),
            Text('${_qty(e.kg)} kg',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            if (e.outstanding > 0.009) ...[
              const SizedBox(width: 10),
              Text('Due ${_money(e.outstanding)}',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.danger)),
            ],
          ]),
        ]),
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
      body = RefreshableList(onRefresh: _load, children: [
        EmptyState(
            icon: Icons.error_outline_rounded, message: _error!, hint: 'Pull down to try again'),
      ]);
    } else {
      body = RefreshableList(
        onRefresh: _load,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (_isAdmin) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: SegmentedControl<String>(
                  value: _scope,
                  onChanged: _changeScope,
                  options: const [
                    SegmentOption(value: 'accountant', label: 'Accountant'),
                    SegmentOption(value: 'cashier', label: 'Cashier'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _summary(list),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: SearchField(
                hint: 'Search customer, invoice, bill no or status',
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              height: 48,
              width: 48,
              decoration: BoxDecoration(
                color: _dateFilter != null
                    ? AppColors.primary.withValues(alpha: 0.1)
                    : Colors.white,
                border: Border.all(
                    color: _dateFilter != null ? AppColors.primary : AppColors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: IconButton(
                onPressed: _pickDateRange,
                tooltip: 'Filter by date',
                icon: Icon(Icons.calendar_month_rounded,
                    color: _dateFilter != null ? AppColors.primary : AppColors.textMuted),
              ),
            ),
          ]),
          if (_dateFilter != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                InputChip(
                  label: Text('${_fmtDate(_dateFilter!.start)} - ${_fmtDate(_dateFilter!.end)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  onDeleted: () => setState(() => _dateFilter = null),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  backgroundColor: AppColors.primary.withValues(alpha: 0.08),
                  side: BorderSide.none,
                ),
              ]),
            ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            EmptyState(
              icon: Icons.storefront_outlined,
              message: 'No wholesale sales found',
              hint: _dateFilter != null || _query.isNotEmpty
                  ? 'Try adjusting your filters'
                  : 'Tap “New sale” to add one',
            )
          else
            if (_isCashier)
              for (final e in list) _tile(e)
            else
              for (final g in _groupByBill(list)) _billGroupCard(g),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isAdmin
            ? 'Wholesale Sales'
            : (_isCashier ? 'Wholesale (Cashier)' : 'Wholesale Entry')),
        actions: [
          if (!_isCashier)
            IconButton(
              icon: const Icon(Icons.price_change_outlined),
              tooltip: 'Customer rates',
              onPressed: _openRates,
            ),
          if (_showDriverDeliveries)
            IconButton(
              tooltip: 'Driver deliveries',
              icon: Badge(
                isLabelVisible: _driverPending > 0,
                label: Text('$_driverPending'),
                child: const Icon(Icons.storefront_outlined),
              ),
              onPressed: _openDriverDeliveries,
            ),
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
              label: const Text('New sale'),
            ),
    );
  }
}


/// One accountant bill (same Bill No) with all its customer rows, as on the web.
class _BillGroup {
  final String billNo;
  final List<WholesaleEntry> rows;
  _BillGroup(this.billNo, this.rows);

  String get date => rows.isEmpty ? '' : rows.first.date;
  double get totalBirds => rows.fold(0, (s, e) => s + e.birds);
  double get totalKg => rows.fold(0, (s, e) => s + e.kg);
  double get totalAmount => rows.fold(0, (s, e) => s + e.amount);
  int get customerCount => rows.map((e) => e.party.trim().toLowerCase()).toSet().length;
  double get originalBirds => rows.fold(0, (m, e) => e.originalBirds > m ? e.originalBirds : m);
  double get originalLoadKg => rows.fold(0, (m, e) => e.originalLoadWeight > m ? e.originalLoadWeight : m);
  double get mortalityBirds => rows.fold(0, (m, e) => e.mortality > m ? e.mortality : m);
  double get mortalityKg => rows.fold(0, (m, e) => e.mortalityWeight > m ? e.mortalityWeight : m);
  double get balanceBirds {
    final v = originalBirds - totalBirds - mortalityBirds;
    return v < 0 ? 0 : v;
  }
  double get balanceKg {
    final v = originalLoadKg - totalKg - mortalityKg;
    return v < 0 ? 0 : v;
  }
  double get beforePct => originalLoadKg > 0 ? (originalLoadKg - totalKg) / originalLoadKg * 100 : 0;
  double get afterPct =>
      originalLoadKg > 0 ? ((originalLoadKg - totalKg) - mortalityKg) / originalLoadKg * 100 : 0;
}