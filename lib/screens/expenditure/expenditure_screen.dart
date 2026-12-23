import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/driver_expense_models.dart';
import '../../models/models.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../services/driver_expense_service.dart';
import '../../services/push_notification_service.dart';
import '../purchase/driver_expense_entries_screen.dart';
import '../../services/expenditure_export_service.dart';
import '../../services/expenditure_print_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';

/// Mobile version of the web Expenditure page: totals, date / head / type
/// filters, group-by-date, and add / edit / delete of expense entries.
class ExpenditureScreen extends StatefulWidget {
  const ExpenditureScreen({super.key});

  @override
  State<ExpenditureScreen> createState() => _ExpenditureScreenState();
}

class _ExpenditureScreenState extends State<ExpenditureScreen> {
  static const _pageSize = 20;
  static const _groupPageSize = 10;

  List<Expenditure> _expenses = [];
  List<String> _heads = [];
  List<String> _vendors = [];
  List<Account> _accounts = [];

  bool _loading = true;
  String? _error;
  int _requestId = 0;

  // Filters
  String? _fromDate; // yyyy-MM-dd (inclusive)
  String? _toDate; // yyyy-MM-dd (inclusive)
  bool _exporting = false;
  String _headFilter = 'all';
  String _typeFilter = 'all'; // all | retail | wholesale (admin only)
  String _query = '';

  // View
  bool _groupByDate = false;
  final Set<String> _expanded = {};
  int _visible = _pageSize;

  AppUser? get _user => context.read<AuthProvider>().user;
  bool get _isAdmin => _user?.isAdmin ?? false;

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

  // ── Driver expenses (reported by drivers, for the wholesale accountant) ──
  int _driverPending = 0;

  /// Accepted driver expenses. They carry the receipt photos and are linked to
  /// an expenditure row by bill no / expenditure id (same as the web page).
  List<DriverExpense> _driverDrafts = [];

  bool get _showDriverExpenses =>
      (_user?.isAccountant ?? false) || (_isAdmin && _typeFilter != 'retail');

  // ── Receipt linking (mirrors web: receiptIdsOf / getLinkedDrafts) ──
  List<String> _receiptIdsOf(DriverExpense d) =>
      d.receiptIds.where((s) => s.isNotEmpty).toList();

  /// Drafts linked to an expenditure row: by bill no, then by entry id.
  List<DriverExpense> _linkedDrafts(Expenditure e) {
    final out = <DriverExpense>[];
    final seen = <String>{};
    for (final d in _driverDrafts) {
      if (e.billNo.isNotEmpty && d.resultBillNo == e.billNo && seen.add(d.id)) {
        out.add(d);
      }
    }
    for (final d in _driverDrafts) {
      if (d.resultId.isNotEmpty && d.resultId == e.id && seen.add(d.id)) {
        out.add(d);
      }
    }
    return out;
  }

  /// Which account paid it: current name (so renames show), else the saved one.
  String _accountNameOf(Expenditure e) {
    if (e.accountId.isNotEmpty) {
      for (final a in _accounts) {
        if (a.id == e.accountId) return a.name;
      }
    }
    if (e.accountName.isNotEmpty) return e.accountName;
    if (e.fromDriverAdvance) return 'Driver advance';
    return '';
  }

  bool _hasReceipts(Expenditure e) =>
      _linkedDrafts(e).any((d) => _receiptIdsOf(d).isNotEmpty);

  Future<void> _loadDriverCount() async {
    if (!_showDriverExpenses) return;
    try {
      final l = await DriverExpenseService.loadForReview(status: 'pending');
      if (mounted) setState(() => _driverPending = l.length);
    } catch (_) {}
  }

  Future<void> _openDriverExpenses() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => DriverExpenseEntriesScreen(
        addTarget: 'expenditure',
        onAdd: _addDriverExpenses,
      ),
    ));
    if (!mounted) return;
    _loadDriverCount();
    _load();
  }

  // Each driver expense opens the normal New Expense form, pre-filled (as the web
  // bell does). Saving creates a wholesale expenditure entry and closes the driver
  // expense; backing out of the form leaves it pending.
  Future<void> _addDriverExpenses(List<DriverExpense> list) async {
    List<DriverExpense> pending;
    try {
      final fresh = await DriverExpenseService.loadForReview(status: 'pending');
      final ids = fresh.map((e) => e.id).toSet();
      pending = list.where((e) => ids.contains(e.id)).toList();
    } catch (_) {
      pending = list;
    }
    if (pending.isEmpty) {
      _toast('These driver expenses are no longer pending');
      return;
    }
    var added = 0;
    for (final x in pending) {
      if (!mounted) return;
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(
          builder: (_) => ExpenseFormPage(
            heads: _heads,
            vendors: _vendors,
            accounts: _accounts,
            isAdmin: _isAdmin,
            defaultWholesale: true,
            driverExpense: x,
          ),
        ),
      );
      if (result == null) break; // backed out -> stays pending
      try {
        await ExpenditureService.createWithId(
          date: result['date'],
          head: result['head'],
          amount: result['amount'],
          accountId: result['accountId'],
          newAccount: result['newAccount'] as Map<String, dynamic>?,
          vendor: result['vendor'],
          notes: result['notes'],
          isWholesale: true,
          // Paid from the cash already given to the driver: no account is charged.
          fromDriverAdvance: result['fromDriverAdvance'] == true,
          // The server closes and links the driver expense in the same request.
          driverExpenseId: x.id,
        );
        added++;
      } catch (e) {
        _toast('Save failed: $e');
        break;
      }
    }
    if (added > 0) {
      _toast('Added $added driver expense${added > 1 ? 's' : ''} to expenditure');
    }
  }

  Future<void> _load() async {
    _loadDriverCount();
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ExpenditureService.getAll(),
        AccountService.getAccounts(),
        // Accepted driver expenses (for receipt photos). Non-fatal if it fails.
        DriverExpenseService.loadForReview(status: 'added')
            .catchError((_) => <DriverExpense>[]),
      ]);
      if (!mounted || id != _requestId) return;
      final bundle = results[0] as ExpenditureBundle;
      setState(() {
        _expenses = bundle.expenses;
        _heads = bundle.heads;
        _vendors = bundle.vendors;
        _accounts = results[1] as List<Account>;
        _driverDrafts = results[2] as List<DriverExpense>;
      });
    } catch (e) {
      if (mounted && id == _requestId) {
        setState(() => _error = 'Could not load expenditure');
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  // ── Formatting helpers ─────────────────────────────────────────
  String _money(double v) {
    final hasFraction = (v - v.roundToDouble()).abs() > 0.004;
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: hasFraction ? 2 : 0,
    ).format(v);
  }

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _display(String isoDay) {
    final d = parseAppDate(isoDay);
    if (d == null) return isoDay;
    return DateFormat('dd-MM-yyyy').format(d);
  }

  String get _today => _iso(DateTime.now());

  // ── Derived data ───────────────────────────────────────────────
  List<Expenditure> get _forDate => (_fromDate == null && _toDate == null)
      ? _expenses
      : _expenses.where((e) {
          final d = e.dayKey; // yyyy-MM-dd, so string compare is date compare
          if (_fromDate != null && d.compareTo(_fromDate!) < 0) return false;
          if (_toDate != null && d.compareTo(_toDate!) > 0) return false;
          return true;
        }).toList();

  List<Expenditure> get _filtered {
    final q = _query.trim().toLowerCase();
    return _forDate.where((e) {
      if (_headFilter != 'all' && e.head != _headFilter) return false;
      if (_isAdmin) {
        if (_typeFilter == 'wholesale' && !e.isWholesale) return false;
        if (_typeFilter == 'retail' && e.isWholesale) return false;
      }
      if (q.isNotEmpty &&
          !matchesQuery(q, [e.head, e.vendor, e.billNo, e.notes, e.mode])) {
        return false;
      }
      return true;
    }).toList();
  }

  double _sum(Iterable<Expenditure> list) =>
      list.fold<double>(0, (s, e) => s + e.amount);

  bool get _hasFilters =>
      _fromDate != null ||
      _toDate != null ||
      _headFilter != 'all' ||
      _typeFilter != 'all' ||
      _query.trim().isNotEmpty;

  void _resetPaging() {
    _visible = _groupByDate ? _groupPageSize : _pageSize;
    _expanded.clear();
  }

  void _clearFilters() {
    setState(() {
      _fromDate = null;
      _toDate = null;
      _headFilter = 'all';
      _typeFilter = 'all';
      _query = '';
      _resetPaging();
    });
  }

  // ── Date range filter ──────────────────────────────────────────
  Future<void> _pickFrom() async {
    final initial = parseAppDate(_fromDate ?? _toDate ?? _today) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'From date',
    );
    if (picked == null) return;
    setState(() {
      _fromDate = _iso(picked);
      // keep the range valid
      if (_toDate != null && _toDate!.compareTo(_fromDate!) < 0) _toDate = _fromDate;
      _resetPaging();
    });
  }

  Future<void> _pickTo() async {
    final initial = parseAppDate(_toDate ?? _fromDate ?? _today) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'To date',
    );
    if (picked == null) return;
    setState(() {
      _toDate = _iso(picked);
      if (_fromDate != null && _fromDate!.compareTo(_toDate!) > 0) _fromDate = _toDate;
      _resetPaging();
    });
  }

  void _stepDay(int days) {
    final d = parseAppDate(_fromDate ?? _today) ?? DateTime.now();
    final next = _iso(DateTime(d.year, d.month, d.day + days));
    setState(() {
      _fromDate = next;
      _toDate = next;
      _resetPaging();
    });
  }

  String get _rangeLabel {
    if (_fromDate != null && _toDate != null) {
      return _fromDate == _toDate
          ? _display(_fromDate!)
          : '${_display(_fromDate!)} to ${_display(_toDate!)}';
    }
    if (_fromDate != null) return 'from ${_display(_fromDate!)}';
    if (_toDate != null) return 'up to ${_display(_toDate!)}';
    return '';
  }

  // ── Excel export (exports exactly what the filters currently show) ──
  String get _filterSummary {
    final parts = <String>[];
    if (_fromDate != null || _toDate != null) parts.add('Date: $_rangeLabel');
    if (_headFilter != 'all') parts.add('Head: $_headFilter');
    if (_isAdmin && _typeFilter != 'all') parts.add('Type: $_typeFilter');
    if (_query.trim().isNotEmpty) parts.add('Search: ${_query.trim()}');
    if (parts.isEmpty) parts.add('All records');
    return parts.join('  •  ');
  }

  Future<void> _export({bool share = false}) async {
    final rows = _filtered;
    if (rows.isEmpty) {
      _toast('No expenses to export');
      return;
    }
    setState(() => _exporting = true);
    try {
      final done = await ExpenditureExportService.exportAndShare(
        rows,
        filterSummary: _filterSummary,
        accountNameOf: _accountNameOf,
        share: share,
      );
      if (done && !share) _toast('Saved to Downloads');
    } catch (e) {
      _toast('Export failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _print() async {
    final rows = _filtered;
    if (rows.isEmpty) {
      _toast('No expenses to print');
      return;
    }
    setState(() => _exporting = true);
    try {
      await ExpenditurePrintService.printReport(
        rows,
        filterSummary: _filterSummary,
        accountNameOf: _accountNameOf,
      );
    } catch (e) {
      _toast('Print failed: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ── Add / edit / delete ────────────────────────────────────────
  Future<void> _openForm({Expenditure? editing}) async {
    final user = _user;
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormPage(
          editing: editing,
          heads: _heads,
          vendors: _vendors,
          accounts: _accounts,
          isAdmin: user?.isAdmin ?? false,
          defaultWholesale: user?.isAccountant ?? false,
        ),
      ),
    );
    if (result == null || !mounted) return;

    var queued = false; // true = saved as a draft (no internet)
    try {
      if (editing != null) {
        await ExpenditureService.update(
          id: editing.id,
          date: result['date'],
          head: result['head'],
          amount: result['amount'],
          vendor: result['vendor'],
          notes: result['notes'],
          isWholesale: _isAdmin ? result['isWholesale'] as bool : null,
          // Only entries that already store their account move money on edit.
          accountId: editing.accountId.isNotEmpty ? result['accountId'] : '',
        );
        _toast(editing.accountId.isNotEmpty
            ? 'Expense updated'
            : editing.fromDriverAdvance
                ? 'Updated. It was paid from the driver\'s advance, so no account balance changed.'
                : 'Updated. This is an older expense, so no account balance changed.');
      } else {
        final created = await ExpenditureService.create(
          date: result['date'],
          head: result['head'],
          amount: result['amount'],
          accountId: result['accountId'],
          newAccount: result['newAccount'] as Map<String, dynamic>?,
          vendor: result['vendor'],
          notes: result['notes'],
          isWholesale: result['isWholesale'] as bool,
        );
        queued = created.queued;
        _toast(created.queued
            ? 'No internet: saved as a draft. It will be sent automatically.'
            : (created.billNo.isNotEmpty ? 'Saved as ${created.billNo}' : 'Expense saved'));
      }
      if (!queued) await _load();
    } catch (e) {
      _toast('Save failed: $e');
    }
  }

  Future<void> _confirmDelete(Expenditure e) async {
    final account = e.accountId.isEmpty ? '' : _accountNameOf(e);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete expense'),
        content: Text(
          'Delete ${e.head} (${_money(e.amount)})? This cannot be undone.'
          '${account.isEmpty ? '' : ' The amount goes back to $account.'}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final refunded = await ExpenditureService.delete(e.id);
      _toast(refunded
          ? 'Expense deleted, amount returned to the account'
          : 'Expense deleted successfully');
      await _load();
    } catch (err) {
      _toast('Delete failed: $err');
    }
  }

  /// Eye icon: shows the note and, for driver expenses, the receipt photos
  /// uploaded by the driver (same as the web "Notes & Receipts" modal).
  void _viewNote(Expenditure e) {
    final drafts = _linkedDrafts(e)
        .where((d) => _receiptIdsOf(d).isNotEmpty)
        .toList();
    final hasReceipts = drafts.isNotEmpty;
    final title = e.notes.isNotEmpty && hasReceipts
        ? '${e.head} — Notes & Receipts'
        : hasReceipts
            ? '${e.head} — Receipts'
            : '${e.head} — Note';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (e.notes.isNotEmpty) Text(e.notes),
                if (hasReceipts) ...[
                  const SizedBox(height: 14),
                  Text(
                    'DRIVER RECEIPT${drafts.fold<int>(0, (s, d) => s + _receiptIdsOf(d).length) > 1 ? 'S' : ''}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                for (final d in drafts)
                  for (final entry in _receiptIdsOf(d).asMap().entries) ...[
                    const SizedBox(height: 10),
                    _ReceiptPhoto(
                      key: ValueKey('${d.id}-${entry.value}'),
                      draft: d,
                      receiptId: entry.value,
                      index: entry.key,
                    ),
                  ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ── UI ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenditure'),
        actions: [
          if (_showDriverExpenses)
            IconButton(
              tooltip: 'Driver expenses',
              icon: Badge(
                isLabelVisible: _driverPending > 0,
                label: Text('$_driverPending'),
                child: const Icon(Icons.local_gas_station_outlined),
              ),
              onPressed: _openDriverExpenses,
            ),
          if (_exporting)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: 'Print and export',
              enabled: !_loading,
              onSelected: (v) {
                if (v == 'print') _print();
                if (v == 'save') _export();
                if (v == 'share') _export(share: true);
              },
              itemBuilder: (_) => [
                _menuItem('print', Icons.print_outlined, 'Print'),
                _menuItem('save', Icons.download_rounded, 'Download Excel'),
                _menuItem('share', Icons.share_outlined, 'Share Excel'),
              ],
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _buildBody(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : () => _openForm(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New expense'),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) =>
      PopupMenuItem(
        value: value,
        child: Row(children: [
          Icon(icon, size: 18),
          const SizedBox(width: 12),
          Text(label),
        ]),
      );

  Widget _buildBody() {
    if (_loading && _expenses.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _expenses.isEmpty) {
      return RefreshableList(
        onRefresh: _load,
        children: [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            message: _error!,
            hint: 'Pull down to try again',
          ),
        ],
      );
    }

    final forDate = _forDate;
    final filtered = _filtered;

    return RefreshableList(
      onRefresh: _load,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        _totalCard(forDate),
        const SizedBox(height: 14),
        SearchField(
          hint: 'Search head, vendor, bill no or notes',
          onChanged: (v) => setState(() {
            _query = v;
            _resetPaging();
          }),
        ),
        const SizedBox(height: 10),
        _dateRow(),
        if (_fromDate != null || _toDate != null) _allDatesButton(),
        const SizedBox(height: 10),
        _headRow(),
        if (_isAdmin) ...[
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _typeFilter,
            options: const [
              SegmentOption(value: 'all', label: 'All types'),
              SegmentOption(value: 'retail', label: 'Retail'),
              SegmentOption(value: 'wholesale', label: 'Wholesale'),
            ],
            onChanged: (v) => setState(() {
              _typeFilter = v;
              _resetPaging();
            }),
          ),
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ResultSummary(
                'Showing ${filtered.length} entr${filtered.length == 1 ? 'y' : 'ies'}'
                ' • ${_money(_sum(filtered))}',
              ),
            ),
            if (_hasFilters)
              TextButton.icon(
                onPressed: _clearFilters,
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Clear all'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
          ],
        ),
        _groupToolbar(),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          EmptyState(
            icon: Icons.account_balance_wallet_outlined,
            message: _hasFilters
                ? 'No expenses found for the selected filters'
                : 'No expenses recorded yet',
            hint: _hasFilters ? null : 'Tap “New expense” to add your first one',
          )
        else if (_groupByDate)
          ..._groupedList(filtered)
        else
          ..._flatList(filtered),
      ],
    );
  }

  Widget _totalCard(List<Expenditure> forDate) {
    Widget split(String label, double v, IconData icon) => Expanded(
          child: Row(
            children: [
              Icon(icon, size: 16, color: Colors.white70),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    Text(
                      _money(v),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.warning, AppColors.amber],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: AppShadow.tinted(AppColors.amber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _rangeLabel.isNotEmpty
                ? 'Total Expenses — $_rangeLabel'
                : 'Total Expenses',
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _money(_sum(forDate)),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (_isAdmin) ...[
            const Divider(color: Colors.white24, height: 22),
            Row(
              children: [
                split('Wholesale', _sum(forDate.where((e) => e.isWholesale)),
                    Icons.account_balance_rounded),
                const SizedBox(width: 12),
                split('Retail', _sum(forDate.where((e) => !e.isWholesale)),
                    Icons.payments_rounded),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _dateRow() {
    Widget box(String label, String? iso, VoidCallback onTap) {
      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            alignment: Alignment.center,
            child: Text(
              iso != null ? _display(iso) : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: iso != null ? AppColors.textPrimary : AppColors.textMuted,
              ),
            ),
          ),
        ),
      );
    }

    // Arrows step one day at a time (like the web page). They are off while
    // a multi-day range is selected.
    final singleDay = _fromDate == _toDate;
    Widget arrow(IconData icon, String tip, int days, bool enabled) => IconButton(
          tooltip: tip,
          icon: Icon(icon),
          visualDensity: VisualDensity.compact,
          onPressed: enabled ? () => _stepDay(days) : null,
        );

    return Row(
      children: [
        arrow(Icons.chevron_left_rounded, 'Previous day', -1, singleDay),
        box('From date', _fromDate, _pickFrom),
        const SizedBox(width: 8),
        box('To date', _toDate, _pickTo),
        arrow(Icons.chevron_right_rounded, 'Next day', 1,
            singleDay && _fromDate != null && _fromDate!.compareTo(_today) < 0),
      ],
    );
  }

  Widget _allDatesButton() => Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => setState(() {
            _fromDate = null;
            _toDate = null;
            _resetPaging();
          }),
          icon: const Icon(Icons.close_rounded, size: 14),
          label: const Text('All dates'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.danger,
            visualDensity: VisualDensity.compact,
          ),
        ),
      );

  Widget _headRow() {
    // Heads that actually appear in data are covered by the heads master.
    final options = <String>{..._heads, ..._expenses.map((e) => e.head)}
        .where((h) => h.isNotEmpty)
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final value = options.contains(_headFilter) ? _headFilter : 'all';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          icon: const Icon(Icons.expand_more_rounded),
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
          items: [
            const DropdownMenuItem(value: 'all', child: Text('All heads')),
            ...options.map((h) => DropdownMenuItem(value: h, child: Text(h))),
          ],
          onChanged: (v) => setState(() {
            _headFilter = v ?? 'all';
            _resetPaging();
          }),
        ),
      ),
    );
  }

  Widget _groupToolbar() {
    return Row(
      children: [
        FilterChip(
          label: const Text('Group by date'),
          avatar: const Icon(Icons.calendar_month_rounded, size: 16),
          selected: _groupByDate,
          showCheckmark: false,
          selectedColor: AppColors.primaryLight,
          onSelected: (v) => setState(() {
            _groupByDate = v;
            _resetPaging();
          }),
        ),
        if (_groupByDate) ...[
          const Spacer(),
          TextButton(
            onPressed: () => setState(() {
              _expanded
                ..clear()
                ..addAll(_filtered.map((e) => e.dayKey));
            }),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Expand all'),
          ),
          TextButton(
            onPressed: () => setState(_expanded.clear),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Collapse all'),
          ),
        ],
      ],
    );
  }

  List<Widget> _flatList(List<Expenditure> list) {
    final shown = list.take(_visible).toList();
    return [
      for (final e in shown) ...[
        _ExpenseTile(
          expense: e,
          accountName: _accountNameOf(e),
          money: _money,
          dateLabel: _display(e.dayKey),
          showType: _isAdmin,
          hasReceipts: _hasReceipts(e),
          onNote: (e.notes.isEmpty && !_hasReceipts(e)) ? null : () => _viewNote(e),
          onEdit: () => _openForm(editing: e),
          onDelete: () => _confirmDelete(e),
        ),
        const SizedBox(height: 8),
      ],
      if (list.length > shown.length)
        Center(
          child: TextButton(
            onPressed: () => setState(() => _visible += _pageSize),
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            child: Text('Show more (${list.length - shown.length} left)'),
          ),
        ),
    ];
  }

  List<Widget> _groupedList(List<Expenditure> list) {
    final map = <String, List<Expenditure>>{};
    for (final e in list) {
      map.putIfAbsent(e.dayKey, () => []).add(e);
    }
    final days = map.keys.toList()..sort((a, b) => b.compareTo(a));
    final shownDays = days.take(_visible).toList();

    return [
      for (final day in shownDays) ...[
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: () => setState(() {
                  if (!_expanded.add(day)) _expanded.remove(day);
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(
                        _expanded.contains(day)
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _display(day),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${map[day]!.length} ${map[day]!.length == 1 ? 'entry' : 'entries'}',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                      const Spacer(),
                      Text(
                        _money(_sum(map[day]!)),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_expanded.contains(day))
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Column(
                    children: [
                      for (final e in map[day]!) ...[
                        _ExpenseTile(
                          expense: e,
                          accountName: _accountNameOf(e),
                          money: _money,
                          dateLabel: _display(e.dayKey),
                          showType: _isAdmin,
                          flat: true,
                          hasReceipts: _hasReceipts(e),
                          onNote: (e.notes.isEmpty && !_hasReceipts(e))
                              ? null
                              : () => _viewNote(e),
                          onEdit: () => _openForm(editing: e),
                          onDelete: () => _confirmDelete(e),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (days.length > shownDays.length)
        Center(
          child: TextButton(
            onPressed: () => setState(() => _visible += _groupPageSize),
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            child: Text('Show more days (${days.length - shownDays.length} left)'),
          ),
        ),
    ];
  }
}

// ──────────────────────────────────────────────────────────────────
// Receipt photo (fetched on demand, tap to view full screen)
// ──────────────────────────────────────────────────────────────────
class _ReceiptPhoto extends StatefulWidget {
  final DriverExpense draft;
  final String receiptId;
  final int index;

  const _ReceiptPhoto({
    super.key,
    required this.draft,
    required this.receiptId,
    required this.index,
  });

  @override
  State<_ReceiptPhoto> createState() => _ReceiptPhotoState();
}

class _ReceiptPhotoState extends State<_ReceiptPhoto> {
  late Future<Uint8List> _future = _fetch();

  Future<Uint8List> _fetch() {
    // Service now returns the raw image bytes for the requested receipt.
    return DriverExpenseService.loadReceipt(
      widget.draft.id,
      receiptId: widget.receiptId,
    );
  }

  void _retry() => setState(() => _future = _fetch());

  void _openFull(Uint8List bytes) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('Receipt ${widget.index + 1}'),
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Image.memory(bytes),
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Loading photo ${widget.index + 1}…',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          );
        }
        if (snap.hasError || snap.data == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Could not load photo ${widget.index + 1}.',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                TextButton(onPressed: _retry, child: const Text('Retry')),
              ],
            ),
          );
        }
        final bytes = snap.data!;
        return GestureDetector(
          onTap: () => _openFull(bytes),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Unsupported image',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// List tile
// ──────────────────────────────────────────────────────────────────
class _ExpenseTile extends StatelessWidget {
  final Expenditure expense;
  final String accountName;
  final String Function(double) money;
  final String dateLabel;
  final bool showType;
  final bool flat;
  final bool hasReceipts;
  final VoidCallback? onNote;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _ExpenseTile({
    required this.expense,
    required this.accountName,
    required this.money,
    required this.dateLabel,
    required this.showType,
    required this.onEdit,
    required this.onDelete,
    this.flat = false,
    this.hasReceipts = false,
    this.onNote,
  });

  Widget _chip(IconData? icon, String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final meta = <String>[
      if (!flat) dateLabel,
      if (e.vendor.isNotEmpty) e.vendor,
      if (e.billNo.isNotEmpty) e.billNo,
    ].join('  ·  ');
    final paidBy = accountName.isEmpty ? e.mode : '${e.mode} · $accountName';
    // Cards inside a day group sit on white, so they use the page tint.
    final chipBg = flat ? Colors.white : AppColors.bgPage;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.amberLight,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Text(
                e.head.isEmpty ? '?' : e.head.characters.first.toUpperCase(),
                style: const TextStyle(
                  color: AppColors.amber,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.head.isEmpty ? '(no head)' : e.head,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(e.amount),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 15,
                color: AppColors.danger,
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: 'More',
              padding: EdgeInsets.zero,
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, size: 18, color: AppColors.blue),
                      SizedBox(width: 12),
                      Text('Edit expense'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                      SizedBox(width: 12),
                      Text('Delete expense'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _chip(
              e.mode == 'Cash'
                  ? Icons.account_balance_wallet_outlined
                  : Icons.account_balance_outlined,
              paidBy,
              AppColors.textSecondary,
              chipBg,
            ),
            if (showType)
              _chip(
                null,
                e.isWholesale ? 'Wholesale' : 'Retail',
                e.isWholesale ? AppColors.indigo : AppColors.primary,
                e.isWholesale ? AppColors.indigoLight : AppColors.primaryLight,
              ),
          ],
        ),
        if (e.notes.isNotEmpty || hasReceipts)
          InkWell(
            onTap: onNote,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Row(
                children: [
                  Icon(
                    hasReceipts ? Icons.receipt_long_outlined : Icons.sticky_note_2_outlined,
                    size: 14,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      e.notes.isNotEmpty ? e.notes : 'Receipt attached',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                  ),
                  const Icon(Icons.visibility_outlined, size: 14, color: AppColors.primary),
                ],
              ),
            ),
          ),
      ],
    );

    if (flat) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.bgPage,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: content,
      );
    }
    return AppCard(padding: const EdgeInsets.all(12), child: content);
  }
}

// ──────────────────────────────────────────────────────────────────
// Add / edit form
// ──────────────────────────────────────────────────────────────────
class ExpenseFormPage extends StatefulWidget {
  final Expenditure? editing;
  final List<String> heads;
  final List<String> vendors;
  final List<Account> accounts;
  final bool isAdmin;
  final bool defaultWholesale;

  /// A driver's reported expense used to pre-fill a NEW entry.
  final DriverExpense? driverExpense;

  const ExpenseFormPage({
    super.key,
    this.editing,
    required this.heads,
    required this.vendors,
    required this.accounts,
    required this.isAdmin,
    required this.defaultWholesale,
    this.driverExpense,
  });

  @override
  State<ExpenseFormPage> createState() => _ExpenseFormPageState();
}

class _ExpenseFormPageState extends State<ExpenseFormPage> {
  static const _addNew = '__add_new__';

  late final TextEditingController _date;
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  final _newHead = TextEditingController();
  final _newVendor = TextEditingController();
  final _newAccName = TextEditingController();
  final _newAccBalance = TextEditingController();
  late final TextEditingController _vendorCtrl;

  /// ISO (yyyy-MM-dd) source of truth. The visible `_date` field shows the
  /// friendly dd-MM-yyyy format instead.
  late String _dateIso;

  String? _head;
  bool _addingHead = false;
  String _vendor = ''; // '' = none
  bool _addingVendor = false;
  bool _addingAccount = false;
  String _newAccType = 'cash'; // 'cash' | 'bank'
  String? _accountId;
  late bool _isWholesale;

  // Bumped to force a dropdown to rebuild with a fresh initial value.
  int _headKey = 0;

  bool get _isEdit => widget.editing != null;

  /// An older / driver-advance entry that never charged an account.
  bool get _legacyEdit => _isEdit && widget.editing!.accountId.isEmpty;

  /// Admin sees every account, so offer only the chosen channel's ones (plus
  /// shared accounts), the channel's own first.
  List<Account> get _channelAccounts {
    if (!widget.isAdmin) return widget.accounts;
    final want = _isWholesale ? 'wholesale_accountant' : 'retail_cashier';
    final other = _isWholesale ? 'retail_cashier' : 'wholesale_accountant';
    final list = widget.accounts.where((a) => a.role != other);
    return [
      ...list.where((a) => a.role == want),
      ...list.where((a) => a.role != want),
    ];
  }

  Account? get _selectedAccount {
    for (final a in widget.accounts) {
      if (a.id == _accountId) return a;
    }
    return null;
  }

  void _selectDefaultAccount() {
    final list = _channelAccounts;
    _accountId = list.isEmpty ? null : list.first.id;
  }

  Future<void> _openAccountPicker() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AccountPickerSheet(
        accounts: _channelAccounts,
        selected: _accountId,
        addNewValue: _addNew,
        allowNew: !_isEdit,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked == _addNew) {
        _addingAccount = true;
        _accountId = null;
        _newAccName.clear();
        _newAccBalance.clear();
        _newAccType = 'cash';
      } else {
        _accountId = picked;
      }
    });
  }

  static String _isoFromDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _displayFromIso(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}-${parts[1]}-${parts[0]}';
  }

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    final now = DateTime.now();
    final todayIso = _isoFromDate(now);

    final dx = widget.driverExpense;
    String dateIso = (e != null && e.dayKey.isNotEmpty) ? e.dayKey : todayIso;
    if (e == null && dx != null) {
      final pd = parseAppDate(dx.date);
      if (pd != null && !pd.isAfter(now)) dateIso = _isoFromDate(pd);
    }
    _dateIso = dateIso;
    _date = TextEditingController(text: _displayFromIso(_dateIso));
    final startAmount = e?.amount ?? (dx?.amount ?? 0);
    _amount = TextEditingController(
      text: (e == null && dx == null)
          ? ''
          : (startAmount % 1 == 0 ? startAmount.toStringAsFixed(0) : startAmount.toString()),
    );
    _notes = TextEditingController(
      text: e?.notes ??
          (dx == null
              ? ''
              : (dx.notes.isNotEmpty
                  ? dx.notes
                  : 'Driver: ${dx.driverName}${dx.vehicleNo.isNotEmpty ? ' (${dx.vehicleNo})' : ''}')),
    );
    _isWholesale = e?.isWholesale ?? (dx != null ? true : widget.defaultWholesale);

    if (e != null) {
      _head = e.head;
      _vendor = e.vendor;
    } else if (dx != null) {
      _head = dx.head.isNotEmpty ? dx.head : (widget.heads.isNotEmpty ? widget.heads.first : null);
      _vendor = dx.vendorName;
    } else if (widget.heads.isNotEmpty) {
      _head = widget.heads.contains('Labour') ? 'Labour' : widget.heads.first;
    }

    _vendorCtrl = TextEditingController(text: _vendor);

    if (e == null) {
      _selectDefaultAccount();
    } else if (e.accountId.isNotEmpty) {
      _accountId = e.accountId;
    }
  }

  @override
  void dispose() {
    _date.dispose();
    _amount.dispose();
    _notes.dispose();
    _newHead.dispose();
    _newVendor.dispose();
    _newAccName.dispose();
    _newAccBalance.dispose();
    _vendorCtrl.dispose();
    super.dispose();
  }

  List<String> get _headOptions {
    final set = <String>{...widget.heads};
    if (widget.editing != null && widget.editing!.head.isNotEmpty) {
      set.add(widget.editing!.head);
    }
    final dx = widget.driverExpense;
    if (dx != null && dx.head.isNotEmpty) set.add(dx.head);
    return set.toList();
  }

  List<String> get _vendorOptions {
    final set = <String>{...widget.vendors};
    if (widget.editing != null && widget.editing!.vendor.isNotEmpty) {
      set.add(widget.editing!.vendor);
    }
    final dx = widget.driverExpense;
    if (dx != null && dx.vendorName.isNotEmpty) set.add(dx.vendorName);
    return set.toList();
  }

  String get _billPreview {
    if (_isEdit) return widget.editing!.billNo;
    final d = _dateIso;
    final parts = d.length >= 10 ? d.substring(0, 10).split('-') : <String>[];
    final y = parts.isNotEmpty ? parts[0] : '';
    final yy = y.length >= 2 ? y.substring(y.length - 2) : y.padLeft(2, '0');
    final mm = parts.length > 1 ? parts[1].padLeft(2, '0') : '01';
    return '${_isWholesale ? 'WS' : 'RET'}-$yy-$mm-0001';
  }

  Future<void> _pickDate() async {
    final initial = parseAppDate(_dateIso) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(DateTime.now()) ? DateTime.now() : initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() {
      _dateIso = _isoFromDate(picked);
      _date.text = _displayFromIso(_dateIso);
    });
  }

  void _setVendor(String v) {
    _vendor = v;
    _vendorCtrl.text = v;
  }

  Future<void> _openVendorPicker(List<String> vendorOptions) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _VendorPickerSheet(
        vendors: vendorOptions,
        selected: _vendor,
        addNewValue: _addNew,
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == _addNew) {
      setState(() {
        _addingVendor = true;
        _newVendor.clear();
      });
      return;
    }
    setState(() => _setVendor(picked));
  }

  void _msg(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _submit() {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;
    if (amount <= 0) {
      _msg('Please enter a valid positive amount');
      return;
    }

    final head = _addingHead ? _newHead.text.trim() : (_head ?? '').trim();
    if (head.isEmpty) {
      _msg(_addingHead ? 'Enter a new head name' : 'Please select a head');
      return;
    }

    final vendor = _addingVendor ? _newVendor.text.trim() : _vendor.trim();
    if (_addingVendor && vendor.isEmpty) {
      _msg('Enter a new vendor name');
      return;
    }

    if (parseAppDate(_dateIso) == null) {
      _msg('Enter a valid date');
      return;
    }

    Map<String, dynamic>? newAccount;
    final fromAdvance = !_isEdit && widget.driverExpense != null;
    if (!_isEdit && !fromAdvance) {
      if (_addingAccount) {
        final accName = _newAccName.text.trim();
        if (accName.isEmpty) {
          _msg('Enter a new account name');
          return;
        }
        final opening =
            double.tryParse(_newAccBalance.text.trim().replaceAll(',', '')) ?? 0;
        if (opening < 0) {
          _msg('Opening balance cannot be negative');
          return;
        }
        final dup = widget.accounts
            .any((a) => a.name.trim().toLowerCase() == accName.toLowerCase());
        if (dup) {
          _msg('An account named "$accName" already exists');
          return;
        }
        if (opening < amount) {
          _msg('Insufficient balance in $accName');
          return;
        }
        newAccount = {
          'name': accName,
          'type': _newAccType,
          'openingBalance': opening,
        };
      } else {
        Account? acc;
        for (final a in widget.accounts) {
          if (a.id == _accountId) acc = a;
        }
        if (acc == null) {
          _msg('Please select a valid account');
          return;
        }
        if (acc.balance < amount) {
          _msg('Insufficient balance in ${acc.name}');
          return;
        }
      }
    }

    if (_isEdit && !_legacyEdit && _selectedAccount == null) {
      _msg('Please select a valid account');
      return;
    }

    Navigator.pop(context, {
      'date': _dateIso,
      'head': head,
      'amount': amount,
      'accountId': (newAccount != null || fromAdvance) ? '' : (_accountId ?? ''),
      'newAccount': newAccount,
      'vendor': vendor,
      'notes': _notes.text.trim(),
      'isWholesale': _isWholesale,
      'fromDriverAdvance': fromAdvance,
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.amber;
    final headOptions = _headOptions;
    final vendorOptions = _vendorOptions;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Expense' : 'New Expense'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEdit
                  ? 'Editing: ${widget.editing!.head}'
                  : 'Record a business expense and deduct it from an account',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),

            // ── Date + Head ──────────────────────────────────────
            // Side by side in the normal case. When adding a new head we
            // stack so the text input and its cancel button get full width.
            if (_addingHead)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label('Date'),
                  TextField(
                    controller: _date,
                    readOnly: true,
                    onTap: _pickDate,
                    decoration: const InputDecoration(
                      hintText: 'DD-MM-YYYY',
                      suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _label('Head — new'),
                  TextField(
                    controller: _newHead,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(hintText: 'Type new head name'),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _addingHead = false;
                        _newHead.clear();
                        _head = headOptions.isNotEmpty ? headOptions.first : null;
                        _headKey++;
                      }),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Cancel'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Date'),
                        TextField(
                          controller: _date,
                          readOnly: true,
                          onTap: _pickDate,
                          decoration: const InputDecoration(
                            hintText: 'DD-MM-YYYY',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 14),
                            suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
                            suffixIconConstraints:
                                BoxConstraints(minWidth: 36, minHeight: 36),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Head'),
                        DropdownButtonFormField<String>(
                          key: ValueKey('head-$_headKey'),
                          initialValue: headOptions.contains(_head) ? _head : null,
                          isExpanded: true,
                          isDense: true,
                          hint: const Text('Select head',
                              overflow: TextOverflow.ellipsis),
                          items: [
                            ...headOptions.map((h) => DropdownMenuItem(
                                  value: h,
                                  child: Text(h, overflow: TextOverflow.ellipsis),
                                )),
                            const DropdownMenuItem(
                              value: _addNew,
                              child: Text('+ Add New Head',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == _addNew) {
                              setState(() {
                                _addingHead = true;
                                _newHead.clear();
                              });
                              return;
                            }
                            setState(() => _head = v);
                          },
                          decoration: const InputDecoration(
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 12),

            _label('Amount (₹)'),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: 'Enter amount'),
            ),
            const SizedBox(height: 12),

            if (!_isEdit && widget.driverExpense != null) ...[
              _label('Account'),
              Text(
                'Paid from the cash already given to the driver. No account balance changes.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
            ] else if (_legacyEdit) ...[
              _label('Account'),
              Text(
                'Not charged to an account (${widget.editing!.mode}). Editing will not change any balance.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
            ] else ...[
              _label('Account'),
              if (_addingAccount) ...[
                TextField(
                  controller: _newAccName,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration:
                      const InputDecoration(hintText: 'e.g. SBI Current Account'),
                ),
                const SizedBox(height: 10),
                SegmentedControl<String>(
                  value: _newAccType,
                  onChanged: (v) => setState(() => _newAccType = v),
                  options: const [
                    SegmentOption(value: 'cash', label: 'Cash'),
                    SegmentOption(value: 'bank', label: 'Bank'),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _newAccBalance,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Opening balance (optional)',
                    hintText: '0',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() {
                      _addingAccount = false;
                      _newAccName.clear();
                      _newAccBalance.clear();
                      _newAccType = 'cash';
                      _selectDefaultAccount();
                    }),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Pick an existing account'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                ),
              ] else
                InkWell(
                  onTap: _openAccountPicker,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      suffixIcon: Icon(Icons.expand_more_rounded),
                    ),
                    child: Text(
                      _selectedAccount == null
                          ? 'Select account'
                          : '${_selectedAccount!.displayLabel} — ${_rupees(_selectedAccount!.balance)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
            ],

            _label('Vendor (optional)'),
            if (_addingVendor) ...[
              TextField(
                controller: _newVendor,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Type new vendor name'),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _addingVendor = false;
                    _newVendor.clear();
                    _setVendor('');
                  }),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Cancel'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ),
            ] else
              TextField(
                controller: _vendorCtrl,
                readOnly: true,
                onTap: () => _openVendorPicker(vendorOptions),
                decoration: const InputDecoration(
                  hintText: 'No vendor selected',
                  suffixIcon: Icon(Icons.arrow_drop_down_rounded),
                ),
              ),
            const SizedBox(height: 12),

            _label('Bill No (auto-generated)'),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.bgPage,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                _billPreview.isEmpty ? '—' : _billPreview,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  color: AppColors.textMuted,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(height: 12),

            _label('Expense type'),
            Align(
              alignment: Alignment.centerLeft,
              child: IgnorePointer(
                ignoring: !widget.isAdmin,
                child: Opacity(
                  opacity: widget.isAdmin ? 1 : 0.6,
                  child: SegmentedControl<bool>(
                    value: _isWholesale,
                    dense: true,
                    options: const [
                      SegmentOption(value: false, label: 'Retail'),
                      SegmentOption(value: true, label: 'Wholesale'),
                    ],
                    onChanged: (v) => setState(() {
                      if (v == _isWholesale) return;
                      _isWholesale = v;
                      if (!_legacyEdit && !_addingAccount) _selectDefaultAccount();
                    }),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            _label('Notes'),
            TextField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(hintText: 'Enter notes (optional)'),
            ),
            const SizedBox(height: 24),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _submit,
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: Text(
                      _isEdit ? 'Update Expense' : 'Save Expense',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _rupees(double v) =>
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2).format(v);

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      );
}

// ──────────────────────────────────────────────────────────────────
// Searchable vendor picker (bottom sheet)
// ──────────────────────────────────────────────────────────────────
class _VendorPickerSheet extends StatefulWidget {
  final List<String> vendors;
  final String selected;
  final String addNewValue;

  const _VendorPickerSheet({
    required this.vendors,
    required this.selected,
    required this.addNewValue,
  });

  @override
  State<_VendorPickerSheet> createState() => _VendorPickerSheetState();
}

class _VendorPickerSheetState extends State<_VendorPickerSheet> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.vendors
        : widget.vendors.where((v) => v.toLowerCase().contains(q)).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (context, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Search vendor',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    if (q.isEmpty)
                      ListTile(
                        leading: const Icon(Icons.block_rounded, size: 20),
                        title: const Text('No vendor selected'),
                        selected: widget.selected.isEmpty,
                        onTap: () => Navigator.pop(context, ''),
                      ),
                    for (final v in filtered)
                      ListTile(
                        title: Text(v, overflow: TextOverflow.ellipsis),
                        selected: v == widget.selected,
                        onTap: () => Navigator.pop(context, v),
                      ),
                    if (filtered.isEmpty && q.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'No vendors match your search',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ),
                      ),
                    ListTile(
                      leading: const Icon(Icons.add_rounded, color: AppColors.primary),
                      title: const Text(
                        'Add New Vendor',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () => Navigator.pop(context, widget.addNewValue),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Searchable account picker (bottom sheet)
// ──────────────────────────────────────────────────────────────────
class _AccountPickerSheet extends StatefulWidget {
  final List<Account> accounts;
  final String? selected;
  final String addNewValue;
  final bool allowNew;

  const _AccountPickerSheet({
    required this.accounts,
    required this.selected,
    required this.addNewValue,
    required this.allowNew,
  });

  @override
  State<_AccountPickerSheet> createState() => _AccountPickerSheetState();
}

class _AccountPickerSheetState extends State<_AccountPickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.accounts
        .where((a) => a.name.toLowerCase().contains(q))
        .toList();
    final money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.55,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search accounts',
                  prefixIcon: Icon(Icons.search_rounded, size: 20),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const Center(
                      child: Text('No accounts found',
                          style: TextStyle(color: AppColors.textMuted)),
                    )
                  : ListView(
                      children: [
                        for (final a in list)
                          ListTile(
                            leading: Icon(a.isBank
                                ? Icons.account_balance_outlined
                                : Icons.account_balance_wallet_outlined),
                            title: Text(a.name, overflow: TextOverflow.ellipsis),
                            subtitle: Text(a.isBank ? 'Bank' : 'Cash'),
                            trailing: Text(
                              money.format(a.balance),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: a.balance < 0
                                    ? AppColors.danger
                                    : AppColors.textSecondary,
                              ),
                            ),
                            selected: a.id == widget.selected,
                            onTap: () => Navigator.pop(context, a.id),
                          ),
                      ],
                    ),
            ),
            if (widget.allowNew)
              SafeArea(
                top: false,
                child: ListTile(
                  leading: const Icon(Icons.add_rounded, color: AppColors.primary),
                  title: const Text(
                    'Add New Account',
                    style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
                  onTap: () => Navigator.pop(context, widget.addNewValue),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
