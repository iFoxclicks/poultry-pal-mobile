import 'cash_bank_screen.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../widgets/business_toggle.dart';
import '../../models/models.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/search_picker.dart';

class ReceiptsPaymentsScreen extends StatefulWidget {
  const ReceiptsPaymentsScreen({super.key});

  @override
  State<ReceiptsPaymentsScreen> createState() => _ReceiptsPaymentsScreenState();
}

class _ReceiptsPaymentsScreenState extends State<ReceiptsPaymentsScreen> {
  final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

  List<Voucher> _vouchers = [];
  List<WholesaleSaleSummary> _sales = [];
  List<PurchaseSummary> _purchases = [];
  List<PartyDue> _parties = [];
  List<Account> _accounts = [];

  bool _loading = true;
  String? _error;

  String _tab = 'outstanding';
  String _scope = 'all';
  String _query = '';

  // Outstanding tab: which side to show + its own search box.
  String _pFilter = 'all'; // 'all' | 'receipt' | 'payment'
  String _pQuery = '';

  // Entries tab: type filter + single date filter.
  String _vFilter = 'all'; // 'all' | 'receipt' | 'payment'
  DateTime? _vDate;        // exact day filter

  int _requestId = 0;

  bool get _isAdmin => context.read<AuthProvider>().user?.isAdmin ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scope = _isAdmin && _scope != 'all' ? _scope : null;
      final results = await Future.wait([
        VoucherService.getVouchers(scope: scope),
        SalesService.getWholesaleSales(),
        PurchaseService.getPurchases(),
        PartyService.getAllParties(),
        AccountService.getAccounts(),
      ]);
      if (!mounted || id != _requestId) return;
      setState(() {
        _vouchers = results[0] as List<Voucher>;
        _sales = results[1] as List<WholesaleSaleSummary>;
        _purchases = results[2] as List<PurchaseSummary>;
        _parties = results[3] as List<PartyDue>;
        _accounts = results[4] as List<Account>;
      });
    } catch (e) {
      if (mounted && id == _requestId) {
        setState(() => _error = 'Could not load receipts & payments');
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  // ──────────────────────────────────────────────────────────────
  // Retail / Wholesale (same rule as the web page)
  // ──────────────────────────────────────────────────────────────
  /// 'retail', 'wholesale', or null when the party has no customer type.
  String? _partyChannel(String name) {
    final key = name.trim().toLowerCase();
    for (final p in _parties) {
      if (p.name.trim().toLowerCase() != key) continue;
      if (p.type == 'Retail Customer') return 'retail';
      if (p.type == 'Wholesale Customer' || p.type == 'Supplier') return 'wholesale';
    }
    return null;
  }

  /// A voucher belongs to the side that owns its cash / bank account.
  String? _voucherChannel(Voucher v) {
    for (final a in _accounts) {
      if (a.id != v.accountId) continue;
      if (a.role == 'retail_cashier') return 'retail';
      if (a.role == 'wholesale_accountant') return 'wholesale';
    }
    return null;
  }

  /// The side being shown: admin follows the switch, others see their own.
  String? get _side {
    if (_isAdmin) return _scope == 'all' ? null : _scope;
    final role = context.read<AuthProvider>().user?.role;
    if (role == 'retail_cashier') return 'retail';
    if (role == 'wholesale_accountant') return 'wholesale';
    return null;
  }

  /// Editing keeps every account, so the saved one is always in the list.
  List<Account> _accountsFor(Voucher? editing, PendingInvoice? prefill) {
    if (editing != null) return _accounts;
    final side = _side ??
        (prefill == null
            ? null
            : (prefill.kind == 'payment' ? 'retail' : _partyChannel(prefill.party)));
    if (side == null) return _accounts;
    final role = side == 'retail' ? 'retail_cashier' : 'wholesale_accountant';
    return _accounts.where((a) => a.role == role).toList();
  }

  List<WholesaleSaleSummary> get _pendingReceipts => _sales
      .where((s) => s.outstanding > 0.01 && (_side == null || _partyChannel(s.party) == _side))
      .toList();

  // The app loads retail purchase bills only, so they are hidden on the wholesale side.
  List<PurchaseSummary> get _pendingPayments => _side == 'wholesale'
      ? []
      : _purchases.where((p) => p.outstanding > 0.01).toList();

  // ──────────────────────────────────────────────────────────────
  // Entries filter: type + single date + text search
  // ──────────────────────────────────────────────────────────────
  List<Voucher> get _filteredVouchers {
    final q = _query.trim().toLowerCase();
    final targetDate = _vDate == null
        ? null
        : DateTime(_vDate!.year, _vDate!.month, _vDate!.day);

    return _vouchers.where((v) {
      // Type filter
      if (_vFilter == 'receipt' && !v.isReceipt) return false;
      if (_vFilter == 'payment' && v.isReceipt) return false;

      // Single date filter
      if (targetDate != null) {
        final d = parseAppDate(v.date);
        if (d == null) return false;
        final day = DateTime(d.year, d.month, d.day);
        if (!day.isAtSameMomentAs(targetDate)) return false;
      }

      // Text search
      if (q.isNotEmpty) {
        final hit = v.party.toLowerCase().contains(q) ||
            (v.refNo ?? '').toLowerCase().contains(q) ||
            (v.narration ?? '').toLowerCase().contains(q);
        if (!hit) return false;
      }
      return true;
    }).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Save flow — reconciles the voucher against the linked bill
  // ──────────────────────────────────────────────────────────────
  Future<void> _openForm({
    Voucher? editing,
    PendingInvoice? prefill,
    required String type,
  }) async {
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => VoucherFormPage(
          type: type,
          editing: editing,
          prefill: prefill,
          parties: _parties,
          accounts: _accountsFor(editing, prefill),
        ),
      ),
    );
    if (result == null || !mounted) return;

    final savedAmount = (result['amount'] as num).toDouble();
    var queuedFlag = false; // true = saved as a draft (no internet)

    try {
      if (editing != null) {
        await VoucherService.updateVoucher(
          id: editing.id,
          date: result['date'],
          party: result['party'],
          amount: savedAmount,
          refNo: result['refNo'],
          narration: result['narration'],
          accountId: result['accountId'],
        );
      } else {
        final voucherId = await VoucherService.createVoucher(
          // Settling a bill needs the server straight after, so it can't wait as a draft.
          allowDraft: prefill == null || prefill.id.isEmpty,
          type: type,
          date: result['date'],
          party: result['party'],
          partyId: result['partyId'],
          amount: savedAmount,
          accountId: result['accountId'],
          refNo: result['refNo'],
          narration: result['narration'],
        );
        queuedFlag = voucherId == null;

        if (voucherId != null && prefill != null && prefill.id.isNotEmpty) {
          try {
            final applied = await VoucherService.applyToBill(
              voucherId: voucherId,
              kind: type == 'receipt' ? 'sale' : 'rp',
              billId: prefill.id,
            );
            if (applied <= 0) throw Exception('nothing was left to apply');
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Saved, but couldn\'t reconcile against '
                  '${prefill.invoice.isEmpty ? "the bill" : prefill.invoice}: $e',
                ),
                duration: const Duration(seconds: 6),
              ),
            );
          }
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(editing != null
              ? 'Updated'
              : (queuedFlag
                  ? 'No internet: saved as a draft. It will be sent automatically.'
                  : 'Saved')),
        ),
      );
      if (!queuedFlag) await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Save failed: $e')),
      );
    }
  }

  // ──────────────────────────────────────────────────────────────
  // Force-settle (mark fully paid without creating a voucher)
  // ──────────────────────────────────────────────────────────────
  Future<void> _confirmSettleReceipt(WholesaleSaleSummary r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Mark this bill as fully paid?'),
        content: Text(
          'This sets bill ${r.invoice.isEmpty ? "" : "${r.invoice} "}to fully paid '
          '(${_money.format(r.outstanding)} pending). No receipt voucher is created. '
          'Use this to correct a bill whose payment was already recorded manually.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Mark as Paid'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await SalesService.settleWholesaleSale(r.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bill ${r.invoice} marked as fully paid')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Couldn't settle: $e")),
      );
    }
  }

  Future<void> _confirmSettlePayment(PurchaseSummary p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Mark this bill as fully paid?'),
        content: Text(
          'This sets bill ${p.billNo.isEmpty ? "" : "${p.billNo} "}to fully paid '
          '(${_money.format(p.outstanding)} pending). No payment voucher is created. '
          'Use this to correct a bill whose payment was already recorded manually.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Mark as Paid'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await PurchaseService.settlePurchase(p.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bill ${p.billNo} marked as fully paid')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Couldn't settle: $e")),
      );
    }
  }

  // ──────────────────────────────────────────────────────────────
  // Settle a voucher entry (mirrors the web "Settle" pill).
  // Deletes the voucher, which reverses its effect on the party
  // balance and the bank/cash account.
  // ──────────────────────────────────────────────────────────────
  Future<void> _confirmSettleVoucher(Voucher v) async {
    final isReceipt = v.isReceipt;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Settle this entry?'),
        content: Text(
          'This will cancel the ${isReceipt ? "receipt" : "payment"} of '
          '${_money.format(v.amount)} for ${v.party.isEmpty ? "this party" : v.party}. '
          '${isReceipt ? "The money will be taken back out of the account" : "The money will be added back to the account"} '
          "and the party's balance will be reversed. The record is kept as cancelled.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Settle'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await VoucherService.cancelVoucher(v.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Entry settled')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Settle failed: $e')),
      );
    }
  }

  // Generic delete (kept for the trash icon on the tile).
  Future<void> _confirmDelete(Voucher v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete entry?'),
        content: Text(
          'This reverses its effect on ${v.party}\'s balance and on the ${v.mode} account.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await VoucherService.deleteVoucher(v.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
    }
  }

  // ──────────────────────────────────────────────────────────────
  // Date picker for the Entries tab (Single Date)
  // ──────────────────────────────────────────────────────────────
  Future<void> _pickVDate() async {
    final now = DateTime.now();
    final initial = _vDate ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (picked == null) return;
    if (mounted) setState(() => _vDate = picked);
  }

  Widget _dateChip({
    required String label,
    required bool active,
    required IconData icon,
    required VoidCallback onTap,
    VoidCallback? onClear,
  }) {
    return Material(
      color: active ? AppColors.greenLight : Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(
              color: active ? AppColors.primary : AppColors.border,
              width: active ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 14,
                  color: active ? AppColors.primary : AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? AppColors.primary : AppColors.textPrimary,
                  ),
                ),
              ),
              if (onClear != null)
                GestureDetector(
                  onTap: onClear,
                  child: const Icon(Icons.close_rounded,
                      size: 14, color: AppColors.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Receipts & Payments'),
        actions: [
          IconButton(icon: const Icon(Icons.account_balance_wallet_outlined), tooltip: 'Cash & Bank', onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CashBankScreen()))),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _openForm(type: 'receipt'),
                  icon: const Icon(Icons.south_west_rounded, size: 18),
                  label: const Text('New receipt'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary, minimumSize: const Size(0, 48)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _openForm(type: 'payment'),
                  icon: const Icon(Icons.north_east_rounded, size: 18),
                  label: const Text('New payment'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.amber, minimumSize: const Size(0, 48)),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          if (_isAdmin)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: BusinessToggle<String>(
                         value: _scope,
                         all: 'all',
                         retail: 'retail',
                         wholesale: 'wholesale',
                         onChanged: (v) {
                    setState(() {
                      _scope = v;
                      _vouchers = [];
                      _loading = true;
                    });
                    _load();
                  },
                       ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SegmentedControl<String>(
              value: _tab,
              dense: true,
              options: const [
                SegmentOption(value: 'outstanding', label: 'Outstanding'),
                SegmentOption(value: 'entries', label: 'All Entries'),
              ],
              onChanged: (v) => setState(() => _tab = v),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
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
    return _tab == 'outstanding' ? _buildOutstanding() : _buildEntries();
  }

  // ──────────────────────────────────────────────────────────────
  // Outstanding tab
  // ──────────────────────────────────────────────────────────────
  List<_PendingItem> get _pendingItems {
    final receipts = _pendingReceipts.map((r) => _PendingItem(
          kind: 'receipt',
          id: r.id,
          party: r.party.isEmpty ? '(unknown customer)' : r.party,
          ref: r.invoice,
          date: r.date,
          total: r.amount,
          paid: r.amount - r.outstanding,
          outstanding: r.outstanding,
          sale: r,
        ));
    final payments = _pendingPayments.map((p) => _PendingItem(
          kind: 'payment',
          id: p.id,
          party: p.supplier.isEmpty ? '(unknown supplier)' : p.supplier,
          ref: p.billNo,
          date: p.date,
          dueDate: p.dueDate,
          total: p.amount,
          paid: p.paid,
          outstanding: p.outstanding,
          purchase: p,
        ));
    return [...receipts, ...payments];
  }

  Widget _buildOutstanding() {
    final all = _pendingItems;
    final receipts = all.where((i) => i.isReceipt).toList();
    final payments = all.where((i) => !i.isReceipt).toList();
    double sum(List<_PendingItem> l) => l.fold<double>(0, (t, i) => t + i.outstanding);

    List<_PendingItem> shown(List<_PendingItem> l, String kind) {
      if (_pFilter != 'all' && _pFilter != kind) return <_PendingItem>[];
      return l.where((i) => matchesQuery(_pQuery, [i.party, i.ref])).toList()
        ..sort(_comparePending);
    }

    final shownReceipts = shown(receipts, 'receipt');
    final shownPayments = shown(payments, 'payment');
    final nothingShown = shownReceipts.isEmpty && shownPayments.isEmpty;
    final filtering = _pQuery.trim().isNotEmpty || _pFilter != 'all';

    Widget group(String label, List<_PendingItem> items, Color accent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PendingHeader(
            label: label,
            count: items.length,
            total: _money.format(sum(items)),
            accent: accent,
          ),
          const SizedBox(height: 8),
          ...items.map((i) => _PendingRow(
                item: i,
                channel: i.isReceipt ? _partyChannel(i.party) : 'retail',
                accent: accent,
                money: _money.format,
                onTap: () => _openPendingActions(i),
              )),
          const SizedBox(height: 6),
        ],
      );
    }

    return RefreshableList(
      onRefresh: _load,
      children: [
        Row(
          children: [
            _PendingTile(
              label: 'To receive',
              noun: 'invoice',
              count: receipts.length,
              amount: _money.format(sum(receipts)),
              accent: AppColors.primary,
              tint: AppColors.greenLight,
              icon: Icons.south_west_rounded,
              selected: _pFilter == 'receipt',
              onTap: () =>
                  setState(() => _pFilter = _pFilter == 'receipt' ? 'all' : 'receipt'),
            ),
            const SizedBox(width: 10),
            _PendingTile(
              label: 'To pay',
              noun: 'bill',
              count: payments.length,
              amount: _money.format(sum(payments)),
              accent: AppColors.amber,
              tint: AppColors.amberLight,
              icon: Icons.north_east_rounded,
              selected: _pFilter == 'payment',
              onTap: () =>
                  setState(() => _pFilter = _pFilter == 'payment' ? 'all' : 'payment'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SearchField(
          hint: 'Search party or invoice no',
          initialValue: _pQuery,
          onChanged: (v) => setState(() => _pQuery = v),
        ),
        const SizedBox(height: 12),
        if (nothingShown)
          EmptyState(
            icon: filtering ? Icons.search_off_rounded : Icons.check_circle_outline_rounded,
            message: filtering ? 'No pending items match' : 'Nothing pending',
            hint: filtering
                ? 'Try a different search or tap a card again to clear it'
                : 'All customer invoices and supplier bills are settled',
          )
        else ...[
          if (shownReceipts.isNotEmpty) group('Pending receipts', shownReceipts, AppColors.primary),
          if (shownPayments.isNotEmpty) group('Pending payments', shownPayments, AppColors.amber),
        ],
      ],
    );
  }

  /// Tap a pending row: see the numbers, then record money or (admin) settle.
  void _openPendingActions(_PendingItem i) {
    final accent = i.isReceipt ? AppColors.primary : AppColors.amber;
    final canSettle = _isAdmin && i.id.isNotEmpty;

    Widget row(String label, String value, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
              const Spacer(),
              Text(
                value,
                style: TextStyle(
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  fontSize: bold ? 16 : 14,
                  color: color ?? AppColors.textPrimary,
                ),
              ),
            ],
          ),
        );

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(i.party, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 2),
              Text(
                '${i.ref.isEmpty ? "(no ref)" : i.ref}  ·  ${_fmtDate(i.date)}',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 10),
              const Divider(height: 1, color: AppColors.border),
              row(i.isReceipt ? 'Invoice total' : 'Bill total', _money.format(i.total)),
              const Divider(height: 1, color: AppColors.border),
              row('Paid so far', _money.format(i.paid < 0 ? 0 : i.paid)),
              if ((i.dueDate ?? '').isNotEmpty) ...[
                const Divider(height: 1, color: AppColors.border),
                row('Due date', _fmtDate(i.dueDate!),
                    color: i.overdue ? AppColors.danger : null),
              ],
              const Divider(height: 1, color: AppColors.border),
              row('Outstanding', _money.format(i.outstanding), color: accent, bold: true),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  _openForm(
                    type: i.kind,
                    prefill: PendingInvoice(
                      id: i.id,
                      kind: i.kind,
                      party: i.isReceipt ? i.sale!.party : i.purchase!.supplier,
                      invoice: i.ref,
                      total: i.total,
                      paid: i.paid,
                      outstanding: i.outstanding,
                    ),
                  );
                },
                child: Text(i.isReceipt ? 'Record Receipt' : 'Record Payment'),
              ),
              if (canSettle) ...[
                const SizedBox(height: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent, width: 1.2),
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    if (i.isReceipt) {
                      _confirmSettleReceipt(i.sale!);
                    } else {
                      _confirmSettlePayment(i.purchase!);
                    }
                  },
                  child: const Text('Settle — mark as fully paid'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _totals(List<Voucher> list) {
    var received = 0.0, paid = 0.0;
    for (final v in list) {
      if (v.isReceipt) {
        received += v.amount;
      } else {
        paid += v.amount;
      }
    }
    Widget cell(String label, double value, Color color) => Expanded(
          child: Column(
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(_money.format(value),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
              ),
            ],
          ),
        );
    final net = received - paid;
    return AppCard(
      child: Row(
        children: [
          cell('Received', received, AppColors.primary),
          cell('Paid', paid, AppColors.amber),
          cell('Net', net, net < 0 ? AppColors.danger : AppColors.textPrimary),
        ],
      ),
    );
  }

  Widget _buildEntries() {
    final list = _filteredVouchers;
    final anyFilter = _vFilter != 'all' || _vDate != null;

    return RefreshableList(
      onRefresh: _load,
      children: [
        _totals(list),
        const SizedBox(height: 12),
        SearchField(
          hint: 'Search party, ref no, or narration',
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 12),

        // ── Wrapped in Align so it doesn't stretch ──
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedControl<String>(
            value: _vFilter,
            dense: true,
            options: const [
              SegmentOption(value: 'all', label: 'All'),
              SegmentOption(value: 'receipt', label: 'Receipts'),
              SegmentOption(value: 'payment', label: 'Payments'),
            ],
            onChanged: (v) => setState(() => _vFilter = v),
          ),
        ),
        const SizedBox(height: 12),

        // Single Date Filter
        Row(
          children: [
            Expanded(
              child: _dateChip(
                label: _vDate == null
                    ? 'Filter by exact date'
                    : DateFormat('dd-MM-yyyy').format(_vDate!),
                active: _vDate != null,
                icon: Icons.event_outlined,
                onTap: _pickVDate,
                onClear:
                    _vDate == null ? null : () => setState(() => _vDate = null),
              ),
            ),
          ],
        ),

        if (anyFilter) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _vFilter = 'all';
                _vDate = null;
              }),
              icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
              label: const Text('Clear filters'),
            ),
          ),
        ],

        const SizedBox(height: 8),
        if (list.isEmpty)
          EmptyState(
            icon: Icons.receipt_long_outlined,
            message: _vouchers.isEmpty
                ? 'No entries yet'
                : 'No entries match your filters',
          )
        else
          for (final v in list) ...[
            _VoucherTile(
              voucher: v,
              channel: _voucherChannel(v),
              money: _money,
              canManage: _isAdmin,
              onEdit: () => _openForm(editing: v, type: v.type),
              onSettle: () => _confirmSettleVoucher(v),
              onDelete: () => _confirmDelete(v),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class PendingInvoice {
  final String id;
  final String kind;
  final String party;
  final String invoice;
  final double total;
  final double paid;
  final double outstanding;
  PendingInvoice({
    required this.id,
    required this.kind,
    required this.party,
    required this.invoice,
    required this.total,
    required this.paid,
    required this.outstanding,
  });
}

/// Shows which side of the business a row belongs to.
class _ChannelBadge extends StatelessWidget {
  final String? channel; // 'retail' | 'wholesale' | null
  const _ChannelBadge(this.channel);

  @override
  Widget build(BuildContext context) {
    switch (channel) {
      case 'retail':
        return const StatusPill(
            label: 'Retail',
            icon: Icons.storefront_rounded,
            fg: Color(0xFF1D4ED8),
            bg: Color(0xFFDBEAFE));
      case 'wholesale':
        return const StatusPill(
            label: 'Wholesale',
            icon: Icons.local_shipping_rounded,
            fg: Color(0xFF6D28D9),
            bg: Color(0xFFEDE9FE));
      default:
        return const StatusPill(
            label: 'Not set', fg: AppColors.textMuted, bg: AppColors.bgPage);
    }
  }
}

/// One open invoice (receipt side) or bill (payment side).
class _PendingItem {
  final String kind; // 'receipt' | 'payment'
  final String id;
  final String party;
  final String ref;
  final String date;
  final String? dueDate;
  final double total;
  final double paid;
  final double outstanding;
  final WholesaleSaleSummary? sale;
  final PurchaseSummary? purchase;

  const _PendingItem({
    required this.kind,
    required this.id,
    required this.party,
    required this.ref,
    required this.date,
    required this.total,
    required this.paid,
    required this.outstanding,
    this.dueDate,
    this.sale,
    this.purchase,
  });

  bool get isReceipt => kind == 'receipt';

  DateTime? get when => parseAppDate(date);

  int? get ageDays {
    final d = when;
    if (d == null) return null;
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day).difference(d).inDays;
  }

  bool get overdue {
    final d = parseAppDate(dueDate);
    if (d == null) return false;
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day).isAfter(d);
  }
}

/// Longest-waiting (oldest) first, as on the web. Overdue rows keep their red label.
int _comparePending(_PendingItem a, _PendingItem b) {
  final da = a.when, db = b.when;
  if (da == null && db == null) return 0;
  if (da == null) return 1;
  if (db == null) return -1;
  return da.compareTo(db);
}

String _fmtDate(String raw) {
  final d = parseAppDate(raw);
  return d == null ? raw : DateFormat('dd-MM-yyyy').format(d);
}

// ──────────────────────────────────────────────────────────────────
// Summary tile: tap to show only that side, tap again to show both.
// ──────────────────────────────────────────────────────────────────
class _PendingTile extends StatelessWidget {
  final String label;
  final String noun;
  final int count;
  final String amount;
  final Color accent;
  final Color tint;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PendingTile({
    required this.label,
    required this.noun,
    required this.count,
    required this.amount,
    required this.accent,
    required this.tint,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? tint : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: selected ? accent : AppColors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 14, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  amount,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: accent),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count $noun${count == 1 ? '' : 's'}',
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PendingHeader extends StatelessWidget {
  final String label;
  final int count;
  final String total;
  final Color accent;

  const _PendingHeader({
    required this.label,
    required this.count,
    required this.total,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 8),
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.9,
            color: accent,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$count',
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textMuted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const Spacer(),
        Text(total, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: accent)),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Compact pending row — tap for details and actions.
// ──────────────────────────────────────────────────────────────────
class _PendingRow extends StatelessWidget {
  final _PendingItem item;
  final Color accent;
  final String Function(double) money;
  final VoidCallback onTap;

  final String? channel;

  const _PendingRow({
    required this.item,
    required this.channel,
    required this.accent,
    required this.money,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final age = item.ageDays;
    final ageText = age == null ? '' : (age <= 0 ? 'Today' : '${age}d ago');
    final partial = item.paid > 0.01 && item.total > 0.01;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        onTap: onTap,
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconChip(
                  icon: item.isReceipt ? Icons.south_west_rounded : Icons.north_east_rounded,
                  color: accent,
                  size: 34,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.party,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      _ChannelBadge(channel),
                      const SizedBox(height: 4),
                      Text(
                        '${item.ref.isEmpty ? "(no ref)" : item.ref}  ·  ${_fmtDate(item.date)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      money(item.outstanding),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: accent),
                    ),
                    const SizedBox(height: 2),
                    if (item.overdue)
                      const Text(
                        'OVERDUE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: AppColors.danger,
                        ),
                      )
                    else if (ageText.isNotEmpty)
                      Text(
                        ageText,
                        style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ],
            ),
            if (partial) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: (item.paid / item.total).clamp(0.0, 1.0),
                  color: accent,
                  backgroundColor: AppColors.bgPage,
                  minHeight: 4,
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${money(item.paid)} of ${money(item.total)} paid',
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Voucher tile (All Entries row) — now includes a Settle pill.
// ──────────────────────────────────────────────────────────────────
class _VoucherTile extends StatelessWidget {
  final Voucher voucher;
  final NumberFormat money;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onSettle;
  final VoidCallback onDelete;

  final String? channel;

  const _VoucherTile({
    required this.voucher,
    required this.channel,
    required this.money,
    required this.canManage,
    required this.onEdit,
    required this.onSettle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isReceipt = voucher.isReceipt;
    final accent = isReceipt ? AppColors.primary : AppColors.amber;
    final tint = isReceipt ? AppColors.greenLight : AppColors.amberLight;

    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              isReceipt ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: accent,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(voucher.party.isEmpty ? '(unknown party)' : voucher.party,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                _ChannelBadge(channel),
                const SizedBox(height: 4),
                Text(
                  '${_fmtDate(voucher.date)}  ·  ${voucher.mode}'
                  '${(voucher.refNo ?? '').isNotEmpty ? "  ·  ${voucher.refNo}" : ""}',
                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${isReceipt ? "+" : "−"}${money.format(voucher.amount)}',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: accent),
          ),
          if (canManage)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: 'More',
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'settle') onSettle();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(children: [
                    Icon(Icons.edit_outlined, size: 18, color: AppColors.blue),
                    SizedBox(width: 12),
                    Text('Edit'),
                  ]),
                ),
                PopupMenuItem(
                  value: 'settle',
                  child: Row(children: [
                    Icon(Icons.undo_rounded, size: 18, color: AppColors.amber),
                    SizedBox(width: 12),
                    Text('Settle (cancel entry)'),
                  ]),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(children: [
                    Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                    SizedBox(width: 12),
                    Text('Delete'),
                  ]),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Full-screen form page
// ──────────────────────────────────────────────────────────────────
class VoucherFormPage extends StatefulWidget {
  final String type;                 // 'receipt' | 'payment'
  final Voucher? editing;
  final PendingInvoice? prefill;
  final List<PartyDue> parties;
  final List<Account> accounts;

  const VoucherFormPage({
    super.key,
    required this.type,
    this.editing,
    this.prefill,
    required this.parties,
    required this.accounts,
  });

  @override
  State<VoucherFormPage> createState() => _VoucherFormPageState();
}

class _VoucherFormPageState extends State<VoucherFormPage> {
  late String _type;
  late TextEditingController _date;
  late TextEditingController _amount;
  late TextEditingController _refNo;
  late TextEditingController _narration;
  String? _partyName;
  String? _accountId;

  /// ISO (yyyy-MM-dd) source of truth. The visible `_date` field shows the
  /// friendly dd-MM-yyyy format instead.
  late String _dateIso;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _type = e?.type ?? widget.type;
    final today = DateTime.now();
    final todayIso = _isoFromDate(today);

    _dateIso = (e != null && e.date.isNotEmpty) ? e.date : todayIso;
    _date = TextEditingController(text: _displayFromIso(_dateIso));
    _amount = TextEditingController(
      text: e?.amount.toString() ??
          (widget.prefill?.outstanding.toStringAsFixed(0) ?? ''),
    );
    _refNo = TextEditingController(text: e?.refNo ?? widget.prefill?.invoice ?? '');
    _narration = TextEditingController(text: e?.narration ?? '');
    _partyName = e?.party ?? widget.prefill?.party;
    _accountId = e?.accountId;

    if (e != null && !widget.accounts.any((a) => a.id == _accountId)) {
      _accountId = null; // no saved account, or it was deleted
    } else if (_accountId == null && widget.accounts.isNotEmpty) {
      _accountId = widget.accounts.first.id;
    }
  }

  @override
  void dispose() {
    _date.dispose();
    _amount.dispose();
    _refNo.dispose();
    _narration.dispose();
    super.dispose();
  }

  static String _isoFromDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _displayFromIso(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}-${parts[1]}-${parts[0]}';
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
    if (mounted) setState(() {
      _dateIso = _isoFromDate(picked);
      _date.text = _displayFromIso(_dateIso);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.editing != null;
    final isReceipt = _type == 'receipt';
    final accent = isReceipt ? AppColors.primary : AppColors.amber;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit
            ? 'Edit Entry'
            : isReceipt
                ? 'New Receipt'
                : 'New Payment'),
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
              isReceipt
                  ? 'Money received from a party'
                  : 'Money paid to a party',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),

            if (widget.prefill != null && !isEdit)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isReceipt ? AppColors.greenLight : AppColors.amberLight,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Row(
                  children: [
                    Icon(Icons.link_rounded, size: 16, color: accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Linked to ${widget.prefill!.invoice.isEmpty ? "(no ref)" : widget.prefill!.invoice} '
                        '— saving will reconcile against this bill',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),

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

            _label(isReceipt ? 'Customer' : 'Supplier'),
            SearchPickerField(
              hint: isReceipt ? 'Select customer' : 'Select supplier',
              label: null,
              value: _partyName,
              options: widget.parties.map((p) => p.name).toList(),
              onChanged: (v) => setState(() => _partyName = v),
            ),
            const SizedBox(height: 12),

            _label('Amount (₹)'),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: '0'),
            ),
            const SizedBox(height: 12),

            _label('Account'),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              isExpanded: true,
              items: widget.accounts
                  .map((a) => DropdownMenuItem(
                        value: a.id,
                        child: Text(
                          '${a.displayLabel} — ₹${a.balance.toStringAsFixed(0)}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _accountId = v),
              decoration: const InputDecoration(),
            ),
            const SizedBox(height: 12),

            _label('Ref No'),
            TextField(
              controller: _refNo,
              decoration: const InputDecoration(hintText: 'Cheque / UTR / bill no.'),
            ),
            const SizedBox(height: 12),

            _label('Narration'),
            TextField(
              controller: _narration,
              maxLines: 3,
              decoration: const InputDecoration(hintText: 'Optional note'),
            ),
            const SizedBox(height: 24),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: _submit,
                    child: Text(isEdit ? 'Update' : 'Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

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

  void _submit() {
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Enter a valid amount')));
      return;
    }
    if ((_partyName ?? '').isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Select a party')));
      return;
    }
    if (widget.editing == null && (_accountId ?? '').isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Select an account')));
      return;
    }

    Navigator.pop(context, {
      'date': _dateIso,
      'party': _partyName,
      'partyId': null,
      'amount': amount,
      'accountId': _accountId ?? '',
      'refNo': _refNo.text.trim(),
      'narration': _narration.text.trim(),
    });
  }
}