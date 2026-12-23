import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/daily_report.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/daily_report_service.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import 'reports_screen.dart';

// ──────────────────────────────────────────────────────────────────
// role_reports_screen.dart
//
// The mobile Reports page. It now covers the same ground as the web Daily
// Reports page, for any day or period:
//   • sales, purchases, expenses, salary & wages and the net result
//   • cash & bank (opening, receipts, payments, closing, bank balance)
//   • expenses by head, vouchers, salary / daily-wage payments, stock movement
//   • money still to collect from customers / to pay suppliers (all time)
// plus the sales dashboards it already had (trend, payment split, top items,
// top customers, recent bills / invoices).
//
// Who sees what:
//   retail cashier       -> retail side
//   wholesale accountant -> wholesale side
//   admin                -> both, with an All / Retail / Wholesale toggle
//
// Sales lists load from the endpoints the app already uses; the daily figures
// (purchases incl. wholesale, expenses, vouchers, salaries, stock, cash) come
// from GET /reports/daily so the phone doesn't download every collection.
// ──────────────────────────────────────────────────────────────────

enum _Period { today, week, month, date }

enum _Scope { all, retail, wholesale }

class _Kpi {
  final String label;
  final String value;
  final String? sub;
  final IconData icon;
  final Color color;
  const _Kpi(this.label, this.value, this.icon, this.color, {this.sub});
}

class RoleReportsScreen extends StatefulWidget {
  const RoleReportsScreen({super.key});

  @override
  State<RoleReportsScreen> createState() => _RoleReportsScreenState();
}

class _RoleReportsScreenState extends State<RoleReportsScreen> {
  List<RetailSale> _retail = [];
  List<WholesaleSaleSummary> _wholesale = [];

  DailyReport? _daily;
  String? _dailyError;
  bool _dailyLoading = true;
  int _dailyReq = 0;

  bool _firstLoad = true;
  String? _error;

  _Period _period = _Period.today;
  _Scope _scope = _Scope.all;
  late DateTime _pickedDay;

  late final bool _isAdmin;
  late final bool _isAccountant;

  /// Which side of the business is on screen.
  bool get _showRetail =>
      _isAccountant ? false : (_isAdmin ? _scope != _Scope.wholesale : true);
  bool get _showWholesale =>
      _isAccountant ? true : (_isAdmin ? _scope != _Scope.retail : false);

  final _money0 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _money2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().user;
    _isAdmin = user?.isAdmin ?? false;
    _isAccountant = user?.isAccountant ?? false;
    final now = DateTime.now();
    _pickedDay = DateTime(now.year, now.month, now.day);
    _load();
  }

  // ── Loading ────────────────────────────────────────────────────
  Future<void> _load() async {
    final errors = <String>[];

    Future<void> run(String label, Future<void> Function() job) async {
      try {
        await job();
      } catch (e) {
        errors.add('$label: ${e is ApiException ? e.message : 'could not load'}');
      }
    }

    // Each source loads on its own so one failing endpoint can't blank the rest.
    await Future.wait([
      if (!_isAccountant)
        run('Retail', () async {
          _retail = await SalesService.getRetailSales();
        }),
      if (_isAdmin || _isAccountant)
        run('Wholesale', () async {
          _wholesale = await SalesService.getWholesaleSales();
        }),
      _loadDaily(),
    ]);

    if (!mounted) return;
    setState(() {
      _error = errors.isEmpty ? null : errors.join('\n');
      _firstLoad = false;
    });
  }

  String? get _scopeParam {
    if (!_isAdmin) return null;
    switch (_scope) {
      case _Scope.retail:
        return 'retail';
      case _Scope.wholesale:
        return 'wholesale';
      case _Scope.all:
        return null;
    }
  }

  Future<void> _loadDaily() async {
    final id = ++_dailyReq;
    try {
      final r = _range;
      final d = await DailyReportService.get(from: r.from, to: r.to, scope: _scopeParam);
      if (!mounted || id != _dailyReq) return;
      setState(() {
        _daily = d;
        _dailyError = null;
        _dailyLoading = false;
      });
    } catch (e) {
      if (!mounted || id != _dailyReq) return;
      setState(() {
        // Drop the old figures too, so they are never shown under a new period's label.
        _daily = null;
        _dailyError = e is ApiException ? e.message : 'Could not load the report figures';
        _dailyLoading = false;
      });
    }
  }

  /// Period / scope / day changed: show the spinner and re-fetch the daily figures.
  void _reloadDaily() {
    setState(() {
      _daily = null;
      _dailyLoading = true;
      _dailyError = null;
    });
    _loadDaily();
  }

  // ── Period + grouping helpers ──────────────────────────────────
  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  ({DateTime from, DateTime to}) get _range {
    final today = _today;
    switch (_period) {
      case _Period.today:
        return (from: today, to: today);
      case _Period.week:
        return (from: today.subtract(const Duration(days: 6)), to: today);
      case _Period.month:
        return (from: DateTime(today.year, today.month, 1), to: today);
      case _Period.date:
        return (from: _pickedDay, to: _pickedDay);
    }
  }

  bool _inPeriod(String date) {
    final r = _range;
    return dateInRange(parseAppDate(date), r.from, r.to);
  }

  List<RetailSale> get _retailP => _retail.where((s) => _inPeriod(s.date)).toList();
  List<WholesaleSaleSummary> get _wholesaleP =>
      _wholesale.where((s) => _inPeriod(s.date)).toList();

  double _sum<T>(Iterable<T> list, double Function(T) f) =>
      list.fold(0.0, (a, b) => a + f(b));

  /// key -> total, biggest first.
  List<MapEntry<String, double>> _groupSum<T>(
    Iterable<T> list,
    String Function(T) key,
    double Function(T) value,
  ) {
    final map = <String, double>{};
    for (final x in list) {
      final k = key(x).trim().isEmpty ? 'Unknown' : key(x).trim();
      map[k] = (map[k] ?? 0) + value(x);
    }
    final out = map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return out;
  }

  String _short(double v) {
    if (v >= 100000) return '${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
    return v.toStringAsFixed(0);
  }

  String _trim(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  String _fmtIso(String iso) {
    final d = parseAppDate(iso);
    return d == null ? iso : DateFormat('dd-MM-yyyy').format(d);
  }

  String get _periodLabel {
    switch (_period) {
      case _Period.today:
        return 'today';
      case _Period.week:
        return 'last 7 days';
      case _Period.month:
        return 'this month';
      case _Period.date:
        return _pickedDay == _today ? 'today' : DateFormat('dd MMM yyyy').format(_pickedDay);
    }
  }

  Future<void> _pickDay() async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _pickedDay.isAfter(today) ? today : _pickedDay,
      firstDate: DateTime(today.year - 5),
      lastDate: today,
    );
    if (picked != null && mounted) {
      setState(() => _pickedDay = DateTime(picked.year, picked.month, picked.day));
      _reloadDaily();
    }
  }

  void _shiftDay(int days) {
    final next = _pickedDay.add(Duration(days: days));
    if (next.isAfter(_today)) return;
    setState(() => _pickedDay = DateTime(next.year, next.month, next.day));
    _reloadDaily();
  }

  // ── Small building blocks ──────────────────────────────────────
  Widget _panel(String title, Widget child, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(title, trailing: trailing),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _none(String msg) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(msg, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
      );

  Widget _totalText(String v) =>
      Text(v, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5));

  Widget _kpiGrid(List<_Kpi> items) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: items
              .map(
                (k) => SizedBox(
                  width: w,
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconChip(icon: k.icon, color: k.color, size: 34),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            k.value,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          k.label,
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                        if (k.sub != null)
                          Text(
                            k.sub!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                      ],
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _barRow(String label, String value, double fraction, Color color, {String? sub}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 8),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            ],
          ),
          if (sub != null)
            Text(sub, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0).toDouble(),
              minHeight: 6,
              color: color,
              backgroundColor: AppColors.bgPage,
            ),
          ),
        ],
      ),
    );
  }

  /// One line of a statement: "+ Receipts ........ ₹1,000".
  Widget _flowRow(String sign, String label, double value, {bool strong = false}) {
    final tone = sign == '+'
        ? AppColors.primary
        : (sign == '−' ? AppColors.danger : AppColors.textPrimary);
    return Padding(
      padding: EdgeInsets.only(top: strong ? 6 : 0, bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            child: Text(sign, style: TextStyle(fontWeight: FontWeight.w800, color: tone)),
          ),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 14.5 : 13.5,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            _money0.format(value),
            style: TextStyle(
              fontSize: strong ? 16 : 13.5,
              fontWeight: FontWeight.w800,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }

  Widget _listRow(
    String title,
    String sub,
    String amount, {
    String? status,
    Color? pillFg,
    Color? pillBg,
  }) {
    Color fg = AppColors.textMuted;
    Color bg = AppColors.bgPage;
    final st = (status ?? '').toLowerCase();
    if (pillFg != null && pillBg != null) {
      fg = pillFg;
      bg = pillBg;
    } else if (st == 'paid') {
      fg = AppColors.primary;
      bg = AppColors.primaryLight;
    } else if (st == 'partial') {
      fg = AppColors.warning;
      bg = AppColors.warningLight;
    } else if (st.isNotEmpty) {
      fg = AppColors.danger;
      bg = AppColors.dangerLight;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          if (status != null && status.isNotEmpty) ...[
            StatusPill(label: status, fg: fg, bg: bg),
            const SizedBox(width: 8),
          ],
          Text(amount, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
        ],
      ),
    );
  }

  /// "See all (N)" button that opens the full list in a bottom sheet.
  Widget _seeAll(String title, int total, List<Widget> Function() rows) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => _showRowsSheet(title, rows()),
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text('See all ($total)'),
      ),
    );
  }

  void _showRowsSheet(String title, List<Widget> rows) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        expand: false,
        builder: (ctx, controller) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: rows,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Bars for the last 7 days. [entries] is every (date, amount) that counts.
  Widget _trendPanel(String title, Iterable<MapEntry<String, double>> entries) {
    final today = _today;
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    String key(DateTime d) => '${d.year}-${d.month}-${d.day}';

    final totals = <String, double>{};
    for (final e in entries) {
      final d = parseAppDate(e.key);
      if (d == null) continue;
      totals[key(d)] = (totals[key(d)] ?? 0) + e.value;
    }
    final values = days.map((d) => totals[key(d)] ?? 0.0).toList();
    final maxV = values.fold<double>(0, (a, b) => b > a ? b : a);

    return _panel(
      title,
      SizedBox(
        height: 130,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      values[i] > 0 ? _short(values[i]) : '',
                      style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      height: maxV > 0 ? 4 + 72 * (values[i] / maxV) : 4,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: i == 6 ? AppColors.primary : AppColors.primaryIcon,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      DateFormat('E').format(days[i]).substring(0, 2),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: i == 6 ? FontWeight.w800 : FontWeight.w500,
                        color: i == 6 ? AppColors.textPrimary : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Sections from the server's daily figures ───────────────────
  Widget _dailyPlaceholder() {
    if (_dailyLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppCard(
        color: AppColors.dangerLight,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${_dailyError ?? 'Could not load the report figures'}\n'
                'Sales, expenses, cash and stock for this period are unavailable.',
                style: const TextStyle(color: AppColors.danger, fontSize: 12.5),
              ),
            ),
            TextButton(onPressed: _reloadDaily, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }

  Widget _summarySection(DailyReport d) {
    final both = _showRetail && _showWholesale;
    final unit = both ? 'sales' : (_showWholesale ? 'invoices' : 'bills');
    final salesSub = '${d.salesCount} $unit · ${_trim(d.salesKg)} kg';
    final purchSub = '${d.retailPurchases.count + d.wholesalePurchases.count} bills · '
        '${_trim(d.retailPurchases.kg + d.wholesalePurchases.kg)} kg';
    final net = d.net;
    final loss = net < 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _kpiGrid([
          _Kpi('Sales · $_periodLabel', _money0.format(d.salesTotal), Icons.point_of_sale_rounded,
              AppColors.primary, sub: salesSub),
          _Kpi('Purchases · $_periodLabel', _money0.format(d.purchaseTotal),
              Icons.local_shipping_rounded, AppColors.amber, sub: purchSub),
          _Kpi('Expenses · $_periodLabel', _money0.format(d.expenseTotal),
              Icons.receipt_long_rounded, AppColors.red, sub: '${d.expenseCount} entries'),
          _Kpi('Salary & wages · $_periodLabel', _money0.format(d.payTotal),
              Icons.badge_rounded, AppColors.purple, sub: '${d.payCount} payments'),
        ]),
        const SizedBox(height: 10),
        AppCard(
          color: loss ? AppColors.dangerLight : AppColors.primaryLight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loss ? 'NET LOSS · $_periodLabel' : 'NET PROFIT · $_periodLabel',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: loss ? AppColors.danger : AppColors.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${loss ? '-' : ''}${_money0.format(net.abs())}',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: loss ? AppColors.danger : AppColors.primary,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Sales − purchases − expenses − salary & wages',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _cashPanel(DailyReport d) {
    return Column(children: [
      _ledger('Cash in hand · $_periodLabel', Icons.account_balance_wallet_rounded,
          AppColors.primary, 'Opening cash', d.openingCash, d.cashReceipts, d.cashPayments,
          'Closing cash', d.closingCash),
      _ledger('Bank · $_periodLabel', Icons.account_balance_rounded, AppColors.indigo,
          'Opening balance', d.bankBalance - d.bankReceipts + d.bankPayments,
          d.bankReceipts, d.bankPayments, 'Closing balance', d.bankBalance),
    ]);
  }

  /// Same Particulars / Amount table as the website, with the closing figure as the footer.
  Widget _ledger(String title, IconData icon, Color accent, String openLabel, double opening,
      double received, double paid, String closeLabel, double closing) {
    Widget line(String label, double v,
        {Color? color, bool footer = false}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: footer ? accent.withValues(alpha: 0.09) : null,
          border: const Border(top: BorderSide(color: Color(0xFFE5E7EB))),
        ),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: footer ? FontWeight.w800 : FontWeight.w500)),
          ),
          Text('${v < 0 ? '-' : ''}${_money2.format(v.abs())}',
              style: TextStyle(
                  fontSize: footer ? 18 : 14,
                  fontWeight: footer ? FontWeight.w800 : FontWeight.w600,
                  color: v < 0 ? AppColors.danger : color,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(icon, size: 20, color: accent),
            const SizedBox(width: 8),
            Expanded(
                child: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
          ]),
        ),
        line(openLabel, opening),
        line('Received', received, color: AppColors.primary),
        line('Paid', paid, color: AppColors.danger),
        line(closeLabel, closing, footer: true),
      ]),
    );
  }

  Widget _expensesPanel(DailyReport d) {
    final heads = d.expenseByHead;
    final best = heads.isEmpty ? 0.0 : heads.first.amount;
    return _panel(
      'Expenses · $_periodLabel',
      heads.isEmpty
          ? _none('No expenses $_periodLabel')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final h in heads.take(5))
                  _barRow(h.name, _money0.format(h.amount), best > 0 ? h.amount / best : 0, AppColors.red),
                if (d.expenseRows.isNotEmpty)
                  _seeAll(
                    'Expenses · $_periodLabel',
                    d.expenseCount,
                    () => [
                      for (final e in d.expenseRows)
                        _listRow(
                          e.head.isEmpty ? 'Expense' : e.head,
                          [
                            _fmtIso(e.date),
                            if (e.vendor.isNotEmpty) e.vendor,
                            if (e.mode.isNotEmpty) e.mode,
                            if (e.notes.isNotEmpty) e.notes,
                          ].join(' · '),
                          _money2.format(e.amount),
                        ),
                    ],
                  ),
              ],
            ),
      trailing: _totalText(_money0.format(d.expenseTotal)),
    );
  }

  Widget _vouchersPanel(DailyReport d) {
    List<Widget> rows(Iterable<VoucherRow> list) => [
          for (final v in list)
            _listRow(
              v.party.isEmpty ? (v.isReceipt ? 'Receipt' : 'Payment') : v.party,
              [_fmtIso(v.date), if (v.mode.isNotEmpty) v.mode].join(' · '),
              _money2.format(v.amount),
              status: v.isReceipt ? 'Received' : 'Paid',
              pillFg: v.isReceipt ? AppColors.primary : AppColors.warning,
              pillBg: v.isReceipt ? AppColors.primaryLight : AppColors.warningLight,
            ),
        ];

    return _panel(
      'Vouchers · $_periodLabel',
      d.voucherRows.isEmpty
          ? _none('No receipts or payments $_periodLabel')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _flowRow('+', 'Received', d.voucherReceived),
                _flowRow('−', 'Paid', d.voucherPaid),
                const Divider(height: 8),
                const SizedBox(height: 8),
                ...rows(d.voucherRows.take(3)),
                if (d.voucherCount > 3)
                  _seeAll('Vouchers · $_periodLabel', d.voucherCount, () => rows(d.voucherRows)),
              ],
            ),
    );
  }

  Widget _payPanel(DailyReport d) {
    List<Widget> rows(Iterable<PayRow> list) => [
          for (final p in list)
            _listRow(
              p.name.isEmpty ? 'Employee' : p.name,
              [p.kind, _fmtIso(p.date), if (p.mode.isNotEmpty) p.mode].join(' · '),
              _money2.format(p.amount),
            ),
        ];

    return _panel(
      'Salary & wages · $_periodLabel',
      d.payRows.isEmpty
          ? _none('No salary or wage payments $_periodLabel')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...rows(d.payRows.take(5)),
                if (d.payCount > 5)
                  _seeAll('Salary & wages · $_periodLabel', d.payCount, () => rows(d.payRows)),
              ],
            ),
      trailing: _totalText(_money0.format(d.payTotal)),
    );
  }

  Widget _stockPanel(DailyReport d) {
    List<Widget> rows(Iterable<StockMove> list) => [
          for (final s in list)
            _listRow(
              s.item,
              'Open ${_trim(s.opening)} · In ${_trim(s.inward)} · Out ${_trim(s.outward)}',
              _trim(s.closing),
            ),
        ];

    return _panel(
      'Stock movement · $_periodLabel',
      d.stock.isEmpty
          ? _none('No stock movement $_periodLabel')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...rows(d.stock.take(6)),
                if (d.stock.length > 6)
                  _seeAll('Stock movement · $_periodLabel', d.stock.length, () => rows(d.stock)),
              ],
            ),
    );
  }

  Widget _pendingPayments(DailyReport d) {
    final top = d.payablesTop;
    final best = top.isEmpty ? 0.0 : top.first.amount;
    return _panel(
      'To pay suppliers · ${_money0.format(d.payablesTotal)} · all time',
      top.isEmpty
          ? _none('Nothing pending to suppliers')
          : Column(
              children: [
                for (final t in top.take(5))
                  _barRow(t.name, _money0.format(t.amount), best > 0 ? t.amount / best : 0, AppColors.warning),
              ],
            ),
    );
  }

  // ── Sections worked out from the sales lists ───────────────────
  Widget _retailVsWholesale() {
    final retail = _sum<RetailSale>(_retailP, (s) => s.amount);
    final wholesale = _sum<WholesaleSaleSummary>(_wholesaleP, (s) => s.amount);
    final both = retail + wholesale;
    return _panel(
      'Retail vs wholesale · $_periodLabel',
      Column(
        children: [
          _barRow('Retail', _money0.format(retail), both > 0 ? retail / both : 0, AppColors.primary,
              sub: '${_retailP.length} bills'),
          _barRow('Wholesale', _money0.format(wholesale), both > 0 ? wholesale / both : 0, AppColors.blue,
              sub: '${_wholesaleP.length} invoices'),
        ],
      ),
    );
  }

  Widget _paymentSplit() {
    final list = _retailP;
    final total = _sum<RetailSale>(list, (s) => s.amount);
    final groups = _groupSum<RetailSale>(list, (s) => s.paymentMethod, (s) => s.amount);
    return _panel(
      'Payment split · $_periodLabel',
      groups.isEmpty
          ? _none('No retail sales $_periodLabel')
          : Column(
              children: [
                for (final g in groups)
                  _barRow(
                    g.key,
                    _money0.format(g.value),
                    total > 0 ? g.value / total : 0,
                    g.key.toLowerCase() == 'cash'
                        ? AppColors.primary
                        : (g.key.toLowerCase() == 'upi' ? AppColors.blue : AppColors.purple),
                    sub: total > 0 ? '${(g.value / total * 100).toStringAsFixed(0)}%' : null,
                  ),
              ],
            ),
    );
  }

  Widget _topItems() {
    final list = _retailP;
    final byAmount = <String, double>{};
    final byQty = <String, double>{};
    for (final s in list) {
      for (final i in s.items) {
        final k = i.name.trim().isEmpty ? 'Unknown' : i.name.trim();
        byAmount[k] = (byAmount[k] ?? 0) + i.total;
        byQty[k] = (byQty[k] ?? 0) + i.qty;
      }
    }
    final top = byAmount.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final best = top.isEmpty ? 0.0 : top.first.value;
    return _panel(
      'Top items · $_periodLabel',
      top.isEmpty
          ? _none('No items sold $_periodLabel')
          : Column(
              children: [
                for (final t in top.take(5))
                  _barRow(
                    t.key,
                    _money0.format(t.value),
                    best > 0 ? t.value / best : 0,
                    AppColors.amber,
                    sub: '${_trim(byQty[t.key] ?? 0)} sold',
                  ),
              ],
            ),
    );
  }

  Widget _topCustomers() {
    final top = _groupSum<WholesaleSaleSummary>(_wholesaleP, (s) => s.party, (s) => s.amount);
    final best = top.isEmpty ? 0.0 : top.first.value;
    return _panel(
      'Top customers · $_periodLabel',
      top.isEmpty
          ? _none('No wholesale sales $_periodLabel')
          : Column(
              children: [
                for (final t in top.take(5))
                  _barRow(
                    t.key,
                    _money0.format(t.value),
                    best > 0 ? t.value / best : 0,
                    AppColors.blue,
                  ),
              ],
            ),
    );
  }

  Widget _pendingReceipts() {
    final open = _wholesale.where((s) => s.outstanding > 0.01).toList();
    final top = _groupSum<WholesaleSaleSummary>(open, (s) => s.party, (s) => s.outstanding);
    final best = top.isEmpty ? 0.0 : top.first.value;
    final total = _sum<WholesaleSaleSummary>(open, (s) => s.outstanding);
    return _panel(
      'To collect · ${_money0.format(total)} · all time',
      top.isEmpty
          ? _none('Nothing pending from customers')
          : Column(
              children: [
                for (final t in top.take(5))
                  _barRow(t.key, _money0.format(t.value), best > 0 ? t.value / best : 0, AppColors.red),
              ],
            ),
    );
  }

  Widget _recentBills() {
    final recent = _sortedNewest<RetailSale>(_retail, (s) => s.date).take(5).toList();
    return _panel(
      'Recent bills',
      recent.isEmpty
          ? _none('No bills yet')
          : Column(
              children: [
                for (final s in recent)
                  _listRow(
                    s.customer,
                    '${s.billNo} · ${_fmtIso(s.date)}',
                    _money2.format(s.amount),
                  ),
              ],
            ),
    );
  }

  Widget _recentInvoices() {
    final recent = _sortedNewest<WholesaleSaleSummary>(_wholesale, (s) => s.date).take(5).toList();
    return _panel(
      'Recent invoices',
      recent.isEmpty
          ? _none('No invoices yet')
          : Column(
              children: [
                for (final s in recent)
                  _listRow(
                    s.party,
                    '${s.invoice} · ${_fmtIso(s.date)}',
                    _money2.format(s.amount),
                    status: s.status,
                  ),
              ],
            ),
    );
  }

  /// Newest first by real date (the server returns insertion order, so the
  /// first five rows are not always the five latest bills).
  List<T> _sortedNewest<T>(List<T> list, String Function(T) date) {
    final indexed = list.asMap().entries.toList()
      ..sort((a, b) {
        final da = parseAppDate(date(a.value));
        final db = parseAppDate(date(b.value));
        if (da == null && db == null) return a.key.compareTo(b.key);
        if (da == null) return 1;
        if (db == null) return -1;
        final c = db.compareTo(da);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  Widget _viewAllButton() {
    return OutlinedButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const ReportsScreen()),
      ),
      icon: const Icon(Icons.receipt_long_outlined),
      label: const Text('View all bills'),
      style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
    );
  }

  // ── Page layout (one list, driven by what's on screen) ─────────
  List<Widget> _sections() {
    final d = _daily;
    final out = <Widget>[];

    // Figures from the server (period totals, net, cash, expenses, …).
    if (d == null) {
      out.add(_dailyPlaceholder());
    } else {
      out.add(_summarySection(d));
      out.add(_cashPanel(d));
    }

    // Sales dashboards.
    if (_isAdmin && _showRetail && _showWholesale) out.add(_retailVsWholesale());
    out.add(_trendPanel('Sales · last 7 days', [
      if (_showRetail) ..._retail.map((s) => MapEntry(s.date, s.amount)),
      if (_showWholesale) ..._wholesale.map((s) => MapEntry(s.date, s.amount)),
    ]));
    if (_showRetail) {
      out.add(_paymentSplit());
      out.add(_topItems());
    }
    if (_showWholesale) out.add(_topCustomers());

    // More server figures.
    if (d != null) {
      out.add(_expensesPanel(d));
      out.add(_vouchersPanel(d));
      out.add(_payPanel(d));
      out.add(_stockPanel(d));
    }

    // Money still owed either way (all time, not limited to the period).
    if (_showWholesale) out.add(_pendingReceipts());
    if (d != null) out.add(_pendingPayments(d));

    if (_showRetail) out.add(_recentBills());
    if (_showWholesale) out.add(_recentInvoices());
    out.add(_viewAllButton());
    return out;
  }

  // ── Build ──────────────────────────────────────────────────────
  Widget _dayPicker() {
    final isToday = _pickedDay == _today;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          IconButton(
            onPressed: () => _shiftDay(-1),
            icon: const Icon(Icons.chevron_left_rounded),
            tooltip: 'Previous day',
          ),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _pickDay,
              icon: const Icon(Icons.calendar_today_rounded, size: 16),
              label: Text(
                isToday
                    ? 'Today · ${DateFormat('dd MMM yyyy').format(_pickedDay)}'
                    : DateFormat('EEE, dd MMM yyyy').format(_pickedDay),
              ),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            ),
          ),
          IconButton(
            onPressed: isToday ? null : () => _shiftDay(1),
            icon: const Icon(Icons.chevron_right_rounded),
            tooltip: 'Next day',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _isAdmin ? 'Business Report' : (_isAccountant ? 'Wholesale Report' : 'Retail Report');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _firstLoad
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (_isAdmin) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedControl<_Scope>(
                        value: _scope,
                        dense: true,
                        options: const [
                          SegmentOption(value: _Scope.all, label: 'All'),
                          SegmentOption(value: _Scope.retail, label: 'Retail'),
                          SegmentOption(value: _Scope.wholesale, label: 'Wholesale'),
                        ],
                        onChanged: (v) {
                          if (v == _scope) return;
                          setState(() => _scope = v);
                          _reloadDaily();
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedControl<_Period>(
                      value: _period,
                      dense: true,
                      options: const [
                        SegmentOption(value: _Period.today, label: 'Today'),
                        SegmentOption(value: _Period.week, label: '7 days'),
                        SegmentOption(value: _Period.month, label: 'Month'),
                        SegmentOption(value: _Period.date, label: 'Date'),
                      ],
                      onChanged: (v) {
                        final wasDate = _period == _Period.date;
                        setState(() => _period = v);
                        _reloadDaily();
                        if (v == _Period.date && !wasDate) _pickDay();
                      },
                    ),
                  ),
                  if (_period == _Period.date) _dayPicker(),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    AppCard(
                      color: AppColors.dangerLight,
                      padding: const EdgeInsets.all(12),
                      child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5)),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ..._sections(),
                ],
              ),
            ),
    );
  }
}