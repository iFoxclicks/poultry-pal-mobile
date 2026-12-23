import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../services/invoice_service.dart';
import '../../services/auth_provider.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../utils/table_excel.dart';
import '../../widgets/common.dart';

enum _Scope { all, retail, wholesale }

enum _DateFilter { all, today, week, month, custom }

enum _PayFilter { all, pending, paid }

/// One row in the merged report list (retail bill or wholesale invoice).
class _Entry {
  final bool isRetail;
  final DateTime? date;
  final double amount;
  final RetailSale? retail;
  final WholesaleSaleSummary? wholesale;

  _Entry.fromRetail(RetailSale s)
      : isRetail = true,
        date = parseAppDate(s.date),
        amount = s.amount,
        retail = s,
        wholesale = null;

  _Entry.fromWholesale(WholesaleSaleSummary s)
      : isRetail = false,
        date = parseAppDate(s.date),
        amount = s.amount,
        retail = null,
        wholesale = s;
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<RetailSale> _retail = [];
  List<WholesaleSaleSummary> _wholesale = [];

  bool _firstLoad = true;
  String? _error; // shown as a banner; the other side may still have data

  // What this user is allowed to see:
  //   admin       -> Retail + Wholesale (with an All / Retail / Wholesale toggle)
  //   cashier     -> Retail + the wholesale entries they created themselves
  //   accountant  -> Wholesale only
  late final bool _canRetail;
  late final bool _canWholesale;
  late final bool _isAdmin; // only admins get the All / Retail / Wholesale toggle

  late _Scope _scope;
  String _query = '';
  _DateFilter _dateFilter = _DateFilter.all;
  DateTimeRange? _customRange;
  _PayFilter _payFilter = _PayFilter.all;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().user;
    _isAdmin = user?.isAdmin ?? false;
    _canRetail = user == null || user.isAdmin || user.isCashier;
    _canWholesale = user != null && (user.isAdmin || user.isCashier || user.isAccountant);
    _scope = (_canRetail && _canWholesale)
        ? _Scope.all
        : (_canRetail ? _Scope.retail : _Scope.wholesale);
    _load();
  }

  String _messageFor(Object e) {
    if (e is ApiException) return e.message;
    return 'Could not reach the server. Check your connection.';
  }

  Future<void> _load() async {
    final errors = <String>[];

    Future<void> loadRetail() async {
      try {
        final list = await SalesService.getRetailSales();
        _retail = list;
      } catch (e) {
        errors.add('Retail: ${_messageFor(e)}');
      }
    }

    Future<void> loadWholesale() async {
      try {
        final list = await SalesService.getWholesaleSales();
        _wholesale = list;
      } catch (e) {
        errors.add('Wholesale: ${_messageFor(e)}');
      }
    }

    // Each side loads independently so one failing endpoint can't blank the other.
    await Future.wait([
      if (_canRetail) loadRetail(),
      if (_canWholesale) loadWholesale(),
    ]);

    if (!mounted) return;
    setState(() {
      _error = errors.isEmpty ? null : errors.join('\n');
      _firstLoad = false;
    });
  }

  // ── Filtering ───────────────────────────────────────────────────

  ({DateTime? from, DateTime? to}) get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_dateFilter) {
      case _DateFilter.today:
        return (from: today, to: today);
      case _DateFilter.week:
        return (from: today.subtract(const Duration(days: 6)), to: today);
      case _DateFilter.month:
        return (from: DateTime(now.year, now.month, 1), to: today);
      case _DateFilter.custom:
        return (from: _customRange?.start, to: _customRange?.end);
      case _DateFilter.all:
        return (from: null, to: null);
    }
  }

  List<_Entry> get _entries {
    final range = _range;
    final out = <_Entry>[];

    if (_canRetail && _scope != _Scope.wholesale && _payFilter != _PayFilter.pending) {
      // Retail bills are settled at the counter, so they count as "paid".
      for (final s in _retail) {
        if (!matchesQuery(_query, [s.customer, s.billNo, s.cashier, s.phone])) continue;
        final e = _Entry.fromRetail(s);
        if (!dateInRange(e.date, range.from, range.to)) continue;
        out.add(e);
      }
    }

    if (_canWholesale && _scope != _Scope.retail) {
      for (final s in _wholesale) {
        if (!matchesQuery(_query, [s.party, s.invoice, s.status])) continue;
        final due = s.outstanding > 0.5;
        if (_payFilter == _PayFilter.pending && !due) continue;
        if (_payFilter == _PayFilter.paid && due) continue;
        final e = _Entry.fromWholesale(s);
        if (!dateInRange(e.date, range.from, range.to)) continue;
        out.add(e);
      }
    }

    // Newest first; undated rows sink to the bottom, otherwise keep server order.
    final indexed = out.asMap().entries.toList()
      ..sort((a, b) {
        final da = a.value.date;
        final db = b.value.date;
        if (da == null && db == null) return a.key.compareTo(b.key);
        if (da == null) return 1;
        if (db == null) return -1;
        final c = db.compareTo(da);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _customRange,
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _dateFilter = _DateFilter.custom;
      });
    }
  }

  String get _customLabel {
    final r = _customRange;
    if (r == null) return 'Custom';
    final f = DateFormat('dd-MM-yyyy');
    return '${f.format(r.start)} – ${f.format(r.end)}';
  }

  String get _dateLabel {
    switch (_dateFilter) {
      case _DateFilter.all:
        return 'All time';
      case _DateFilter.today:
        return 'Today';
      case _DateFilter.week:
        return 'Last 7 days';
      case _DateFilter.month:
        return 'This month';
      case _DateFilter.custom:
        return _customLabel;
    }
  }

  String get _payLabel {
    switch (_payFilter) {
      case _PayFilter.all:
        return 'All payments';
      case _PayFilter.pending:
        return 'Pending dues';
      case _PayFilter.paid:
        return 'Fully paid';
    }
  }

  bool get _hasActiveFilters =>
      _query.trim().isNotEmpty || _dateFilter != _DateFilter.all || _payFilter != _PayFilter.all;

  bool get _showPayFilter => _canWholesale && _scope != _Scope.retail;

  int get _activeFilterCount {
    var c = 0;
    if (_dateFilter != _DateFilter.all) c++;
    if (_showPayFilter && _payFilter != _PayFilter.all) c++;
    return c;
  }

  void _clearFilters() {
    setState(() {
      _dateFilter = _DateFilter.all;
      _customRange = null;
      _payFilter = _PayFilter.all;
      _query = '';
    });
  }

  Future<void> _openFilterSheet() async {
    final result = await showModalBottomSheet<_FilterResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FilterSheet(
        initialDateFilter: _dateFilter,
        initialCustomRange: _customRange,
        initialPayFilter: _payFilter,
        showPayFilter: _showPayFilter,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _dateFilter = result.dateFilter;
      _customRange = result.customRange;
      _payFilter = result.payFilter;
    });
  }

  // ── Export ──────────────────────────────────────────────────────

  /// Exports what is on screen: same scope, search and filters.
  Future<void> _export() async {
    final range = _range;
    String? iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);
    final entries = _entries;
    try {
      await exportExcel(
        _scope == _Scope.retail
            ? 'Retail sales bills'
            : _scope == _Scope.wholesale
                ? 'Wholesale sales'
                : 'Sales',
        const ['Bill No', 'Customer', 'Date', 'Type', 'Cashier', 'Phone', 'Total Kg', 'Amount', 'Payment'],
        [
          for (final e in entries)
            if (e.retail case final s?)
              [s.billNo, s.customer, _fmtDate(s.date), 'Retail', s.cashier, s.phone ?? '', s.totalKg, s.amount, s.paymentMethod]
            else
              [e.wholesale!.invoice, e.wholesale!.party, _fmtDate(e.wholesale!.date), 'Wholesale', '', '', '', e.amount, e.wholesale!.status]
        ],
        totals: const {7},
        subtitle: '$_dateLabel  |  ${entries.length} bills',
        from: iso(range.from),
        to: iso(range.to),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Excel file saved')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not save the Excel file. Try again.')));
      }
    }
  }

  // ── UI ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final showScopeToggle = _isAdmin;

    return Scaffold(
      appBar: AppBar(title: const Text('Sales Reports'), actions: [
        IconButton(
          tooltip: 'Export to Excel',
          icon: const Icon(Icons.file_download_outlined),
          onPressed: _entries.isEmpty ? null : _export,
        ),
      ]),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showScopeToggle) ...[
                  SegmentedControl<_Scope>(
                    value: _scope,
                    dense: true,
                    options: const [
                      SegmentOption(value: _Scope.all, label: 'All'),
                      SegmentOption(value: _Scope.retail, label: 'Retail'),
                      SegmentOption(value: _Scope.wholesale, label: 'Wholesale'),
                    ],
                    onChanged: (v) => setState(() {
                      _scope = v;
                      // "Pending" only exists for wholesale, so drop it on Retail.
                      if (v == _Scope.retail) _payFilter = _PayFilter.all;
                    }),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: SearchField(
                        hint: _scope == _Scope.retail
                            ? 'Search customer, bill no, cashier'
                            : _scope == _Scope.wholesale
                                ? 'Search party, invoice no'
                                : 'Search customer, party, bill / invoice no',
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _FilterButton(
                      count: _activeFilterCount,
                      onTap: _openFilterSheet,
                    ),
                  ],
                ),
                if (_hasActiveFilters && _activeFilterCount > 0) ...[
                  const SizedBox(height: 10),
                  _ActiveFiltersBar(
                    dateLabel: _dateFilter == _DateFilter.all ? null : _dateLabel,
                    payLabel: (_showPayFilter && _payFilter != _PayFilter.all) ? _payLabel : null,
                    onClearDate: () => setState(() {
                      _dateFilter = _DateFilter.all;
                      _customRange = null;
                    }),
                    onClearPay: () => setState(() => _payFilter = _PayFilter.all),
                    onClearAll: _clearFilters,
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_firstLoad) {
      return const Center(child: CircularProgressIndicator());
    }

    final entries = _entries;
    final total = entries.fold<double>(0, (s, e) => s + e.amount);
    final nothingLoaded = _retail.isEmpty && _wholesale.isEmpty;

    return RefreshableList(
      onRefresh: _load,
      children: [
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.dangerLight,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$_error\nPull down to retry.',
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (entries.isNotEmpty)
          _TotalsCard(entries: entries, total: total)
        else
          const SizedBox(height: 8),
        if (entries.isEmpty)
          EmptyState(
            icon: _hasActiveFilters ? Icons.search_off_rounded : Icons.receipt_long_outlined,
            message: _hasActiveFilters
                ? 'No sales match your filters'
                : (_error != null && nothingLoaded ? 'Could not load sales' : 'No sales yet'),
            hint: _hasActiveFilters ? 'Try a different search or date range' : null,
          )
        else
          ...entries.map((e) => e.isRetail
              ? _RetailRow(sale: e.retail!)
              : _WholesaleRow(sale: e.wholesale!)),
      ],
    );
  }
}

/// Converts an ISO (yyyy-MM-dd) or already-parsed date string to dd-MM-yyyy.
/// Returns the input unchanged if it can't be parsed.
String _fmtDate(String raw) {
  final d = parseAppDate(raw);
  return d == null ? raw : DateFormat('dd-MM-yyyy').format(d);
}

String _subtitle(String ref, String date) {
  final formatted = date.isEmpty ? '' : _fmtDate(date);
  if (ref.isEmpty) return formatted;
  if (formatted.isEmpty) return ref;
  return '$ref · $formatted';
}

/// Total of the listed sales, with the retail money split by how it was paid.
class _TotalsCard extends StatelessWidget {
  final List<_Entry> entries;
  final double total;
  const _TotalsCard({required this.entries, required this.total});

  @override
  Widget build(BuildContext context) {
    // Same split rule as the website; mixed bills read "Cash ₹x + UPI ₹y".
    final paid = <String, double>{'Cash': 0, 'UPI': 0, 'Card': 0, 'Bank': 0};
    void add(String k, double v) => paid[k] = paid[k]! + v;
    for (final s in entries.map((e) => e.retail).whereType<RetailSale>()) {
      final m = s.paymentMethod.toLowerCase();
      if (m.contains('+')) {
        for (final k in ['Cash', 'UPI']) {
          final hit = RegExp('${k.toLowerCase()}\\s*₹\\s*([\\d.]+)').firstMatch(m);
          add(k, double.tryParse(hit?.group(1) ?? '') ?? 0);
        }
      } else {
        add(m.startsWith('bank') ? 'Bank' : m == 'upi' ? 'UPI' : m == 'card' ? 'Card' : 'Cash', s.amount);
      }
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${entries.length} ${entries.length == 1 ? 'bill' : 'bills'}',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
        Text('₹${CountUpText.format(total)}',
            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
        if (paid.values.any((v) => v > 0)) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in paid.entries)
              if (p.value > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text('${p.key}  ₹${CountUpText.format(p.value)}',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
          ]),
        ],
      ]),
    );
  }
}

class _RetailRow extends StatelessWidget {
  final RetailSale sale;
  const _RetailRow({required this.sale});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Row(
        children: [
          const IconChip(icon: Icons.storefront_outlined, color: AppColors.green, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sale.customer, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(_subtitle(sale.billNo, sale.date), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ],
            ),
          ),
          Text('₹${sale.amount.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        ],
      ),
    );
  }
}

class _WholesaleRow extends StatelessWidget {
  final WholesaleSaleSummary sale;
  const _WholesaleRow({required this.sale});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Row(
        children: [
          const IconChip(icon: Icons.local_shipping_outlined, color: AppColors.teal, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(sale.party, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(_subtitle(sale.invoice, sale.date), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('₹${sale.amount.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              if (sale.outstanding > 0) ...[
                const SizedBox(height: 4),
                StatusPill(
                  label: 'Due ₹${sale.outstanding.toStringAsFixed(0)}',
                  fg: AppColors.warning,
                  bg: AppColors.warningLight,
                ),
              ],
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await InvoiceService.shareWholesaleInvoice(sale);
                  } catch (e) {
                    messenger.showSnackBar(
                      const SnackBar(content: Text('PDF sharing not available on web')),
                    );
                  }
                },
                child: const Padding(
                  padding: EdgeInsets.only(top: 4, left: 4),
                  child: Icon(Icons.share_outlined, size: 17, color: Color(0xFF25D366)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Filter button with active-count badge
// ──────────────────────────────────────────────────────────────────
class _FilterButton extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _FilterButton({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final active = count > 0;
    return Material(
      color: active ? AppColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: active ? AppColors.primary : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.tune_rounded,
                size: 18,
                color: active ? Colors.white : AppColors.textPrimary,
              ),
              if (active) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Active filter chips row
// ──────────────────────────────────────────────────────────────────
class _ActiveFiltersBar extends StatelessWidget {
  final String? dateLabel;
  final String? payLabel;
  final VoidCallback onClearDate;
  final VoidCallback onClearPay;
  final VoidCallback onClearAll;

  const _ActiveFiltersBar({
    required this.dateLabel,
    required this.payLabel,
    required this.onClearDate,
    required this.onClearPay,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final chipCount = (dateLabel != null ? 1 : 0) + (payLabel != null ? 1 : 0);
    if (chipCount == 0) return const SizedBox.shrink();

    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (dateLabel != null)
            _ActiveChip(
              icon: Icons.calendar_today_rounded,
              label: dateLabel!,
              onRemove: onClearDate,
            ),
          if (payLabel != null)
            _ActiveChip(
              icon: Icons.payments_outlined,
              label: payLabel!,
              onRemove: onClearPay,
            ),
          if (chipCount > 1)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: TextButton(
                onPressed: onClearAll,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                child: const Text('Clear all'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActiveChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onRemove;

  const _ActiveChip({
    required this.icon,
    required this.label,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: AppColors.primary),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              onTap: onRemove,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, size: 14, color: AppColors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Filter bottom sheet — commit on Apply
// ──────────────────────────────────────────────────────────────────
class _FilterResult {
  final _DateFilter dateFilter;
  final DateTimeRange? customRange;
  final _PayFilter payFilter;

  const _FilterResult({
    required this.dateFilter,
    required this.customRange,
    required this.payFilter,
  });
}

class _FilterSheet extends StatefulWidget {
  final _DateFilter initialDateFilter;
  final DateTimeRange? initialCustomRange;
  final _PayFilter initialPayFilter;
  final bool showPayFilter;

  const _FilterSheet({
    required this.initialDateFilter,
    required this.initialCustomRange,
    required this.initialPayFilter,
    required this.showPayFilter,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late _DateFilter _date;
  late _PayFilter _pay;
  DateTimeRange? _custom;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDateFilter;
    _pay = widget.initialPayFilter;
    _custom = widget.initialCustomRange;
  }

  String get _customLabel {
    final r = _custom;
    if (r == null) return 'Custom';
    final f = DateFormat('dd-MM-yyyy');
    return '${f.format(r.start)} – ${f.format(r.end)}';
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _custom,
    );
    if (picked != null && mounted) {
      setState(() {
        _custom = picked;
        _date = _DateFilter.custom;
      });
    }
  }

  void _clearAll() {
    setState(() {
      _date = _DateFilter.all;
      _pay = _PayFilter.all;
      _custom = null;
    });
  }

  void _apply() {
    Navigator.pop(
      context,
      _FilterResult(
        dateFilter: _date,
        customRange: _custom,
        payFilter: widget.showPayFilter ? _pay : _PayFilter.all,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 20, color: AppColors.textPrimary),
                  const SizedBox(width: 8),
                  const Text(
                    'Filters',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _clearAll,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size(0, 40),
                    ),
                    child: const Text('Clear all'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _sectionLabel('Date range'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _choice(
                    label: 'All time',
                    selected: _date == _DateFilter.all,
                    onTap: () => setState(() => _date = _DateFilter.all),
                  ),
                  _choice(
                    label: 'Today',
                    selected: _date == _DateFilter.today,
                    onTap: () => setState(() => _date = _DateFilter.today),
                  ),
                  _choice(
                    label: 'Last 7 days',
                    selected: _date == _DateFilter.week,
                    onTap: () => setState(() => _date = _DateFilter.week),
                  ),
                  _choice(
                    label: 'This month',
                    selected: _date == _DateFilter.month,
                    onTap: () => setState(() => _date = _DateFilter.month),
                  ),
                  _choice(
                    label: _customLabel,
                    icon: Icons.date_range_rounded,
                    selected: _date == _DateFilter.custom,
                    onTap: _pickCustom,
                  ),
                ],
              ),
              if (widget.showPayFilter) ...[
                const SizedBox(height: 20),
                _sectionLabel('Payment status'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _choice(
                      label: 'All payments',
                      selected: _pay == _PayFilter.all,
                      onTap: () => setState(() => _pay = _PayFilter.all),
                    ),
                    _choice(
                      label: 'Pending dues',
                      selected: _pay == _PayFilter.pending,
                      onTap: () => setState(() => _pay = _PayFilter.pending),
                    ),
                    _choice(
                      label: 'Fully paid',
                      selected: _pay == _PayFilter.paid,
                      onTap: () => setState(() => _pay = _PayFilter.paid),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _apply,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: const Size(0, 48),
                  ),
                  child: const Text('Apply'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: AppColors.textMuted,
        ),
      );

  Widget _choice({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}