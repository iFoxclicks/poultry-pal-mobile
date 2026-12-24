import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../models/models.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../expenditure/expenditure_screen.dart';
import '../stock/stock_screen.dart';
import '../reports/role_reports_screen.dart';
import '../attendance/attendance_screen.dart';
import '../receipts/receipts_payments_screen.dart';
import '../dues/dues_screen.dart';
import '../settings/settings_screen.dart';
import '../orders/cashier_orders_screen.dart';
import '../inter_channel/inter_channel_screen.dart';
import '../rates/rate_master_screen.dart';
import '../group_master/group_master_screen.dart';
import '../bird_photos/bird_photos_screen.dart';
import '../purchase/purchase_screen.dart';
import '../wholesale/wholesale_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _tab = 0;

  void _goTo(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;

    final keys = user?.isAdmin == true
        ? ['home', 'wholesale', 'expenses', 'reports', 'receipts']
        : ['home', 'purchase', 'wholesale', 'expenses', 'receipts'];

    int indexOf(String k) {
      final i = keys.indexOf(k);
      return i < 0 ? 0 : i;
    }

    Widget screenFor(String k) {
      switch (k) {
        case 'expenses':
          return const ExpenditureScreen();
        case 'stock':
          return const StockScreen();
        case 'reports':
          return const RoleReportsScreen();
        case 'receipts':
          return const ReceiptsPaymentsScreen();
        case 'purchase':
          return PurchaseScreen();
        case 'wholesale':
          return const WholesaleScreen();
        default:
          return _HomeTab(
            navKeys: keys.toSet(),
            // Stock is no longer a bottom-bar tab: open it from the dashboard.
            onSeeStock: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const StockScreen()),
            ),
            onExpenditure: () => _goTo(indexOf('expenses')),
            onReports: () => keys.contains('reports')
                ? _goTo(indexOf('reports'))
                : Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const RoleReportsScreen()),
                  ),
            onAttendance: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AttendanceScreen()),
            ),
          );
      }
    }

    NavigationDestination destFor(String k) {
      switch (k) {
        case 'expenses':
          return const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Expenses',
          );
        case 'stock':
          return const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2_rounded),
            label: 'Stock',
          );
        case 'reports':
          return const NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Reports',
          );
        case 'receipts':
          return const NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Receipts',
          );
        case 'purchase':
          return const NavigationDestination(
            icon: Icon(Icons.local_shipping_outlined),
            selectedIcon: Icon(Icons.local_shipping_rounded),
            label: 'Purchase',
          );
        case 'wholesale':
          return const NavigationDestination(
            icon: Icon(Icons.storefront_outlined),
            selectedIcon: Icon(Icons.storefront_rounded),
            label: 'Wholesale',
          );
        default:
          return const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Dashboard',
          );
      }
    }

    final safeTab = _tab.clamp(0, keys.length - 1);

    return Scaffold(
      body: SafeArea(child: screenFor(keys[safeTab])),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: safeTab,
          onDestinationSelected: _goTo,
          destinations: [for (final k in keys) destFor(k)],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// HOME TAB
// ──────────────────────────────────────────────────────────────────
class _HomeTab extends StatefulWidget {
  /// Keys of the screens already in the bottom navigation.
  final Set<String> navKeys;
  final VoidCallback onSeeStock;
  final VoidCallback onExpenditure;
  final VoidCallback onReports;
  final VoidCallback onAttendance;

  const _HomeTab({
    required this.navKeys,
    required this.onSeeStock,
    required this.onExpenditure,
    required this.onReports,
    required this.onAttendance,
  });

  @override
  State<_HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<_HomeTab> {
  DashboardData? _data;
  bool _loading = true;
  String? _error;
  DateTime? _updatedAt;

  String _scope = 'all';
  String _period = 'daily'; // daily | monthly | yearly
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
      final user = context.read<AuthProvider>().user;
      final effectiveScope = _effectiveScope(user);

      final data = await DashboardService.getDashboard(
        scope: effectiveScope == 'all' ? null : effectiveScope,
        period: _period,
      );
      if (mounted && id == _requestId) {
        setState(() {
          _data = data;
          _updatedAt = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted && id == _requestId) {
        setState(() => _error = 'Could not load dashboard');
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _changeScope(String v) {
    if (v == _scope) return;
    setState(() {
      _scope = v;
      _data = null;
    });
    _load();
  }

  void _changePeriod(String v) {
    if (v == _period) return;
    setState(() => _period = v);
    _load();
  }

  String _effectiveScope(AppUser? user) {
    if (user == null) return 'all';
    if (user.isAdmin) return _scope;
    if (user.isCashier) return 'retail';
    if (user.isAccountant) return 'wholesale';
    return 'all';
  }

  String _roleLabel(String? role) {
    switch (role) {
      case 'admin':
        return 'Admin';
      case 'retail_cashier':
        return 'Retail Cashier';
      case 'wholesale_accountant':
        return 'Wholesale Accountant';
      default:
        return role ?? '';
    }
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String get _noun => switch (_period) {
        'monthly' => 'this month',
        'yearly' => 'this year',
        _ => 'today',
      };

  String _expenseFooter(DashboardData d) {
    final String entriesPart;
    if (d.expenseEntries <= 0) {
      entriesPart = 'No expenses $_noun';
    } else if (d.expenseEntries == 1) {
      entriesPart = '1 entry $_noun';
    } else {
      entriesPart = '${d.expenseEntries} entries $_noun';
    }
    final note = d.expenseNote;
    return (note == null || note.isEmpty) ? entriesPart : '$entriesPart · $note';
  }

  String _purchaseFooter(DashboardData d) {
    final kg = d.purchaseKg;
    final entries = d.purchaseEntries;
    if (kg != null && kg > 0) {
      final base = '${CountUpText.format(kg)} Kg';
      return (entries != null && entries > 0) ? '$base · $entries entries' : base;
    }
    return 'Stock received $_noun';
  }

  Widget _buildHeader(AppUser? user) {
    final name = user?.name ?? user?.username ?? '';
    final trimmed = name.trim();
    final dateText = DateFormat('EEE, d MMM').format(DateTime.now());

    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.primary, AppColors.primaryBright],
            ),
            borderRadius: BorderRadius.circular(AppRadius.md),
            boxShadow: AppShadow.tinted(AppColors.primary),
          ),
          child: Text(
            trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '?',
            style: const TextStyle(
                fontWeight: FontWeight.w700, fontSize: 18, color: Colors.white),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Name gets its own full-width line so it is never squeezed out
              // by the role pill or the action buttons.
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              // Role + greeting/date wrap onto a second line on narrow phones
              // instead of being cut off with "…".
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (user?.role != null)
                    StatusPill(
                      label: _roleLabel(user?.role),
                      fg: AppColors.primary,
                      bg: AppColors.primaryLight,
                    ),
                  Text(
                    '${_greeting()} · $dateText',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        // Retail cashier: retail customers' orders. Wholesale accountant:
        // wholesale customers' orders (the server returns only that desk's orders).
        if (user?.isCashier == true || user?.isAccountant == true) ...[
          const SizedBox(width: 8),
          const OrdersBell(),
          // Entries filled by the other channel (wholesale sale <-> retail purchase)
          // waiting for this desk to accept — same flow as the web bell.
          const SizedBox(width: 8),
          const InterChannelBell(),
        ],
        const SizedBox(width: 8),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: const BorderSide(color: AppColors.border),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            child: const SizedBox(
              width: 42,
              height: 42,
              child: Icon(Icons.settings_outlined,
                  size: 21, color: AppColors.textPrimary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildControls(AppUser? user) {
    return Column(
      children: [
        if (user?.isAdmin == true) ...[
          _PillToggle<String>(
            value: _scope,
            accent: AppColors.primary,
            options: const [
              _ToggleOption('all', 'All', Icons.apps_rounded),
              _ToggleOption('retail', 'Retail', Icons.storefront_rounded),
              _ToggleOption('wholesale', 'Wholesale', Icons.local_shipping_rounded),
            ],
            onChanged: _changeScope,
          ),
          const SizedBox(height: 8),
        ],
        _PillToggle<String>(
          value: _period,
          accent: AppColors.blue,
          options: const [
            _ToggleOption('daily', 'Daily'),
            _ToggleOption('monthly', 'Monthly'),
            _ToggleOption('yearly', 'Yearly'),
          ],
          onChanged: _changePeriod,
        ),
      ],
    );
  }

  Widget _buildUpdatedRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Icon(Icons.schedule_rounded, size: 12, color: AppColors.textMuted),
          const SizedBox(width: 4),
          Text(
            'Updated ${DateFormat('h:mm a').format(_updatedAt!)}',
            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildStaleBanner() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.amberLight,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 16, color: AppColors.amber),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              "Couldn't refresh — showing the last loaded data",
              style: TextStyle(fontSize: 12, color: AppColors.amber),
            ),
          ),
          TextButton(
            onPressed: _load,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Retry', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _in(int i, Widget w) => _FadeIn(key: ValueKey('sec$i'), index: i, child: w);

  List<Widget> _buildContent(DashboardData d, AppUser? user, String scope) {
    final showTrend = _period == 'daily';
    const showStockOverview = true;
    final channelStock = scope == 'all'
        ? d.stock
        : d.stock.where((x) => x.type == null || x.type == scope).toList();

    return [
      _in(0, _NetCard(sales: d.salesValue, expense: d.expenseValue, caption: _noun)),
      const SizedBox(height: 12),
      _in(
        1,
        _KpiCard(
          bg: AppColors.primaryLight,
          iconBg: AppColors.primaryIcon,
          accent: AppColors.primary,
          icon: Icons.trending_up_rounded,
          label: 'Outward — Sales',
          value: d.salesValue,
          trend: showTrend ? d.salesTrend : null,
          footer: switch (scope) {
            'retail' => 'Retail counter sales $_noun',
            'wholesale' => 'Wholesale invoices $_noun',
            _ => 'Retail ₹${CountUpText.format(d.retailSales)}  ·  '
                'Wholesale ₹${CountUpText.format(d.wholesaleSales)}',
          },
        ),
      ),
      const SizedBox(height: 10),
      _in(
        2,
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _KpiCard(
                  bg: AppColors.amberLight,
                  iconBg: AppColors.amberIcon,
                  accent: AppColors.amber,
                  icon: Icons.local_shipping_rounded,
                  label: 'Inward — Purchase',
                  value: d.purchaseValue,
                  footer: _purchaseFooter(d),
                  compact: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  bg: AppColors.dangerLight,
                  iconBg: AppColors.redIcon,
                  accent: AppColors.danger,
                  icon: Icons.trending_down_rounded,
                  label: 'Expenditure',
                  value: d.expenseValue,
                  footer: _expenseFooter(d),
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      _in(
        3,
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _KpiCard(
                  bg: AppColors.blueLight,
                  iconBg: AppColors.blueIcon,
                  accent: AppColors.blue,
                  icon: Icons.account_balance_wallet_rounded,
                  label: 'Cash in hand',
                  value: d.cashBalance,
                  compact: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  bg: AppColors.indigoLight,
                  iconBg: const Color(0xFFC5CAE9),
                  accent: AppColors.indigo,
                  icon: Icons.account_balance_rounded,
                  label: 'Bank balance',
                  value: d.bankBalance,
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      ),
      if (user?.isAdmin == true &&
          scope == 'all' &&
          (d.retailSales > 0 || d.wholesaleSales > 0)) ...[
        const SizedBox(height: 22),
        SectionLabel('Sales split · $_noun'),
        const SizedBox(height: 8),
        _in(4, _SalesSplitCard(retail: d.retailSales, wholesale: d.wholesaleSales)),
      ],
      const SizedBox(height: 22),
      const SectionLabel('Quick actions'),
      const SizedBox(height: 8),
      _in(
        5,
        _QuickActions(
          navKeys: widget.navKeys,
          onExpenditure: widget.onExpenditure,
          onStock: widget.onSeeStock,
          onReports: widget.onReports,
          onAttendance: widget.onAttendance,
        ),
      ),
      const SizedBox(height: 22),
      _in(
        6,
        _InventorySection(
          stock: user?.isAdmin == true && scope == 'all' ? d.stock : channelStock,
          onSeeAll: widget.onSeeStock,
          showOverview: showStockOverview,
          showToggle: user?.isAdmin == true && scope == 'all',
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final d = _data;
    final scope = _effectiveScope(user);

    return RefreshableList(
      onRefresh: _load,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _buildHeader(user),
        const SizedBox(height: 16),
        _buildControls(user),
        if (_updatedAt != null && d != null) _buildUpdatedRow(),
        const SizedBox(height: 14),
        if (_loading && d != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: const LinearProgressIndicator(minHeight: 3),
          ),
          const SizedBox(height: 10),
        ],
        if (_error != null && d != null) _buildStaleBanner(),
        if (_loading && d == null) const _DashSkeleton(),
        if (_error != null && d == null)
          EmptyState(
            icon: Icons.cloud_off_rounded,
            message: _error!,
            hint: 'Pull down to try again',
          ),
        if (d != null) ..._buildContent(d, user, scope),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Full-width pill toggle (scope / period)
// ──────────────────────────────────────────────────────────────────
class _ToggleOption<T> {
  final T value;
  final String label;
  final IconData? icon;
  const _ToggleOption(this.value, this.label, [this.icon]);
}

class _PillToggle<T> extends StatelessWidget {
  final T value;
  final List<_ToggleOption<T>> options;
  final ValueChanged<T> onChanged;
  final Color accent;

  const _PillToggle({
    required this.value,
    required this.options,
    required this.onChanged,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(o.value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: o.value == value ? accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: o.value == value
                        ? [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (o.icon != null) ...[
                        Icon(
                          o.icon,
                          size: 15,
                          color: o.value == value ? Colors.white : AppColors.textMuted,
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        o.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: o.value == value ? Colors.white : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Fade + slide-in (staggered by index)
// ──────────────────────────────────────────────────────────────────
class _FadeIn extends StatelessWidget {
  final int index;
  final Widget child;
  const _FadeIn({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + index * 70),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 16 * (1 - v)), child: c),
      ),
      child: child,
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Loading skeleton (pulsing placeholders instead of a lone spinner)
// ──────────────────────────────────────────────────────────────────
class _Pulse extends StatefulWidget {
  final double height;
  final double radius;
  const _Pulse({required this.height, this.radius = AppRadius.lg});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: Color.lerp(
            AppColors.border.withValues(alpha: 0.35),
            AppColors.border.withValues(alpha: 0.70),
            _c.value,
          ),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

class _DashSkeleton extends StatelessWidget {
  const _DashSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        _Pulse(height: 196),
        SizedBox(height: 12),
        _Pulse(height: 96),
        SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _Pulse(height: 118)),
            SizedBox(width: 10),
            Expanded(child: _Pulse(height: 118)),
          ],
        ),
        SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _Pulse(height: 96)),
            SizedBox(width: 10),
            Expanded(child: _Pulse(height: 96)),
          ],
        ),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Net hero card: Sales − Expenditure for the selected period
// ──────────────────────────────────────────────────────────────────
class _Bubble extends StatelessWidget {
  final double size;
  final double alpha;
  const _Bubble({required this.size, required this.alpha});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: alpha),
      ),
    );
  }
}

class _NetCard extends StatelessWidget {
  final double sales;
  final double expense;
  final String caption;

  const _NetCard({
    required this.sales,
    required this.expense,
    required this.caption,
  });

  Widget _stat({
    required IconData icon,
    required String label,
    required double value,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 14, color: Colors.white),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 1),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '₹${CountUpText.format(value)}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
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

  @override
  Widget build(BuildContext context) {
    final net = sales - expense;
    final positive = net >= 0;
    final colors = positive
        ? const [AppColors.primaryDark, AppColors.primary, AppColors.primaryBright]
        : const [Color(0xFF8E1B1B), AppColors.red, Color(0xFFE53935)];
    final hasData = sales > 0 || expense > 0;
    final spentFrac =
        sales > 0 ? (expense / sales).clamp(0.0, 1.0) : (expense > 0 ? 1.0 : 0.0);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.tinted(colors[1]),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          child: Stack(
            children: [
              const Positioned(
                right: -30,
                top: -30,
                child: _Bubble(size: 130, alpha: 0.08),
              ),
              const Positioned(
                right: 44,
                bottom: -52,
                child: _Bubble(size: 110, alpha: 0.06),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'NET · ${caption.toUpperCase()}',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.80),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                positive
                                    ? Icons.arrow_upward_rounded
                                    : Icons.arrow_downward_rounded,
                                size: 12,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                positive ? 'Profit' : 'Loss',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    CountUpText(
                      value: net.abs(),
                      prefix: positive ? '₹' : '-₹',
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        letterSpacing: -0.8,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        _stat(
                          icon: Icons.arrow_upward_rounded,
                          label: 'Sales',
                          value: sales,
                        ),
                        const SizedBox(width: 8),
                        _stat(
                          icon: Icons.arrow_downward_rounded,
                          label: 'Expenses',
                          value: expense,
                        ),
                      ],
                    ),
                    if (hasData) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        child: LinearProgressIndicator(
                          value: spentFrac,
                          minHeight: 6,
                          color: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        sales > 0
                            ? '${(spentFrac * 100).round()}% of sales spent'
                            : 'No sales recorded $caption',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// KPI card
// ──────────────────────────────────────────────────────────────────
class _TrendChip extends StatelessWidget {
  final double pct;
  const _TrendChip({required this.pct});

  @override
  Widget build(BuildContext context) {
    final up = pct >= 0;
    final color = up ? AppColors.primary : AppColors.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
              size: 11, color: color),
          const SizedBox(width: 2),
          Text(
            '${pct.abs().round()}% vs yesterday',
            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final Color bg;
  final Color iconBg;
  final Color accent;
  final IconData icon;
  final String label;
  final double value;
  final String? footer;
  final double? trend;
  final bool compact;

  const _KpiCard({
    required this.bg,
    required this.iconBg,
    required this.accent,
    required this.icon,
    required this.label,
    required this.value,
    this.footer,
    this.trend,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final number = CountUpText(
      value: value,
      style: TextStyle(
        fontSize: compact ? 20 : 26,
        fontWeight: FontWeight.w700,
        height: 1.1,
        letterSpacing: -0.5,
        color: AppColors.textPrimary,
      ),
    );

    final eyebrow = Text(
      label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        height: 1.3,
        color: AppColors.textSecondary,
      ),
    );

    return Container(
      padding: EdgeInsets.all(compact ? 12 : 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: accent.withValues(alpha: 0.14)),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconChip(icon: icon, color: accent, background: iconBg, size: 34),
                const SizedBox(height: 10),
                eyebrow,
                const SizedBox(height: 4),
                number,
                if (footer != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    footer!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 10.5, color: AppColors.textSecondary),
                  ),
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconChip(icon: icon, color: accent, background: iconBg, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: eyebrow),
                          if (trend != null) _TrendChip(pct: trend!),
                        ],
                      ),
                      const SizedBox(height: 4),
                      number,
                      if (footer != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          footer!,
                          style: const TextStyle(
                              fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Quick actions
// ──────────────────────────────────────────────────────────────────
class _QuickAction {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  /// Bottom-nav key this action duplicates (null = never in the nav).
  final String? navKey;
  const _QuickAction(this.icon, this.label, this.color, this.onTap, [this.navKey]);
}

class _QuickActions extends StatelessWidget {
  final Set<String> navKeys;
  final VoidCallback onExpenditure;
  final VoidCallback onStock;
  final VoidCallback onReports;
  final VoidCallback onAttendance;

  const _QuickActions({
    required this.navKeys,
    required this.onExpenditure,
    required this.onStock,
    required this.onReports,
    required this.onAttendance,
  });

  @override
  Widget build(BuildContext context) {
    final allActions = <_QuickAction>[
      _QuickAction(Icons.account_balance_wallet_rounded, 'Expenses',
          AppColors.primary, onExpenditure, 'expenses'),
      _QuickAction(
        Icons.local_shipping_rounded,
        'Purchase',
        AppColors.blue,
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => PurchaseScreen())),
        'purchase',
      ),
      _QuickAction(
        Icons.storefront_rounded,
        'Wholesale',
        AppColors.teal,
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const WholesaleScreen())),
        'wholesale',
      ),
      _QuickAction(Icons.inventory_2_rounded, 'Stock', AppColors.amber, onStock, 'stock'),
      _QuickAction(Icons.description_rounded, 'Reports', AppColors.primaryBright, onReports, 'reports'),
      _QuickAction(Icons.badge_rounded, 'Attendance', AppColors.purple, onAttendance),
      _QuickAction(
        Icons.request_quote_rounded,
        'Dues',
        AppColors.teal,
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const DuesScreen())),
      ),
      _QuickAction(
        Icons.price_change_rounded,
        'Rates',
        AppColors.indigo,
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const RateMasterScreen())),
      ),
      // Group Master: same roles as the web (admin + retail cashier).
      if (context.read<AuthProvider>().user?.isAdmin == true ||
          context.read<AuthProvider>().user?.isCashier == true)
        _QuickAction(
          Icons.layers_rounded,
          'Groups',
          AppColors.purple,
          () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const GroupMasterScreen())),
        ),
      // Bird photos: staff set the pictures customers see when ordering.
      if (context.read<AuthProvider>().user?.isAdmin == true ||
          context.read<AuthProvider>().user?.isCashier == true ||
          context.read<AuthProvider>().user?.isAccountant == true)
        _QuickAction(
          Icons.add_photo_alternate_rounded,
          'Photos',
          AppColors.teal,
          () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const BirdPhotosScreen())),
        ),
    ];

    // Hide anything that already has a tab in the bottom navigation
    final actions =
        allActions.where((a) => a.navKey == null || !navKeys.contains(a.navKey)).toList();

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Always lay the actions out in two even rows.
          final width = constraints.maxWidth;
          final cols = ((actions.length + 1) ~/ 2).clamp(1, 6);
          final tileW = (width / cols).floorToDouble();
          return Wrap(
            alignment: WrapAlignment.start,
            runSpacing: 12,
            children: [
              for (final a in actions)
                SizedBox(
                  width: tileW,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      onTap: a.onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: a.color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(a.icon, color: a.color, size: 23),
                            ),
                            const SizedBox(height: 7),
                            // Shrinks slightly on narrow phones instead of "Attenda…"
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                a.label,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
// Sales split (admin, "All" scope)
// ──────────────────────────────────────────────────────────────────
class _SalesSplitCard extends StatelessWidget {
  final double retail;
  final double wholesale;
  const _SalesSplitCard({required this.retail, required this.wholesale});

  @override
  Widget build(BuildContext context) {
    final total = retail + wholesale;
    final retailFrac = total > 0 ? retail / total : 0.0;
    final wholesaleFrac = total > 0 ? wholesale / total : 0.0;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: SizedBox(
              height: 8,
              child: total > 0
                  ? Row(
                      children: [
                        Expanded(
                          flex: (retailFrac * 1000).round().clamp(1, 1000),
                          child: Container(color: AppColors.primary),
                        ),
                        Expanded(
                          flex: (wholesaleFrac * 1000).round().clamp(1, 1000),
                          child: Container(color: AppColors.indigo),
                        ),
                      ],
                    )
                  : Container(color: AppColors.bgPage),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SalesSplitLegend(
                  color: AppColors.primary,
                  label: 'Retail',
                  value: retail,
                  pct: retailFrac,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SalesSplitLegend(
                  color: AppColors.indigo,
                  label: 'Wholesale',
                  value: wholesale,
                  pct: wholesaleFrac,
                  alignEnd: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SalesSplitLegend extends StatelessWidget {
  final Color color;
  final String label;
  final double value;
  final double pct;
  final bool alignEnd;

  const _SalesSplitLegend({
    required this.color,
    required this.label,
    required this.value,
    required this.pct,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!alignEnd) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              '${label.toUpperCase()}  ${(pct * 100).toStringAsFixed(0)}%',
              style: const TextStyle(
                fontSize: 10,
                letterSpacing: 0.8,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (alignEnd) ...[
              const SizedBox(width: 6),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '₹${CountUpText.format(value)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Live inventory (overview only — the per-item list lives in Stock)
// ──────────────────────────────────────────────────────────────────
enum _StockLevel { low, medium, good }

_StockLevel _levelOf(StockItem s) {
  if (s.percentage < 35) return _StockLevel.low;
  if (s.percentage < 60) return _StockLevel.medium;
  return _StockLevel.good;
}

class _InventorySection extends StatefulWidget {
  final List<StockItem> stock;
  final VoidCallback onSeeAll;

  /// When false, the aggregate "TOTAL IN STOCK" overview card is hidden.
  final bool showOverview;

  /// Admin only: shows an All / Retail / Wholesale toggle above the donut.
  final bool showToggle;

  const _InventorySection({
    required this.stock,
    required this.onSeeAll,
    this.showOverview = true,
    this.showToggle = false,
  });

  @override
  State<_InventorySection> createState() => _InventorySectionState();
}

class _InventorySectionState extends State<_InventorySection> {
  String _filter = 'retail'; // retail | wholesale

  @override
  Widget build(BuildContext context) {
    final stock = !widget.showToggle
        ? widget.stock
        : widget.stock.where((s) => s.type == _filter).toList();
    final lowCount = stock.where((s) => _levelOf(s) == _StockLevel.low).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(
          'Live inventory',
          trailing: TextButton(
            onPressed: widget.onSeeAll,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('See all', style: TextStyle(fontSize: 12.5)),
                Icon(Icons.chevron_right_rounded, size: 17),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (widget.showToggle) ...[
          _PillToggle<String>(
            value: _filter,
            accent: AppColors.primary,
            options: const [
              _ToggleOption('retail', 'Retail'),
              _ToggleOption('wholesale', 'Wholesale'),
            ],
            onChanged: (v) => setState(() => _filter = v),
          ),
          const SizedBox(height: 10),
        ],
        if (stock.isEmpty)
          const AppCard(
            padding: EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Center(
              child: Text(
                'No stock data yet',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
            ),
          )
        else if (widget.showOverview)
          _InventoryOverview(
            key: ValueKey('inv_$_filter'),
            stock: stock,
            lowCount: lowCount,
          ),
      ],
    );
  }
}

class _Seg {
  final String label;
  final double kg;
  final Color color;
  const _Seg(this.label, this.kg, this.color);
}

// Donut: share of each item in the total Kg stock. Tap a legend row to
// highlight that slice and show its weight in the centre.
class _DonutPainter extends CustomPainter {
  final List<_Seg> segs;
  final double total;
  final int? selected;
  final double progress;

  _DonutPainter({
    required this.segs,
    required this.total,
    required this.selected,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 15.0;
    final rect = Rect.fromLTWH(
      stroke / 2 + 2,
      stroke / 2 + 2,
      size.width - stroke - 4,
      size.height - stroke - 4,
    );

    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = AppColors.bgPage,
    );

    const gap = 0.07; // radians between slices
    var start = -math.pi / 2;
    for (int i = 0; i < segs.length; i++) {
      final full = segs[i].kg / total * math.pi * 2 * progress;
      final isSel = selected == i;
      final dim = selected != null && !isSel;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = isSel ? stroke + 4 : stroke
        ..color = segs[i].color.withValues(alpha: dim ? 0.28 : 1);
      final sweep = segs.length == 1 ? full : (full - gap).clamp(0.0, math.pi * 2);
      if (sweep > 0) {
        canvas.drawArc(rect, start + (segs.length == 1 ? 0 : gap / 2), sweep, false, paint);
      }
      start += full;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.selected != selected || old.progress != progress || old.total != total || old.segs != segs;
}

class _InventoryOverview extends StatefulWidget {
  final List<StockItem> stock;
  final int lowCount;
  const _InventoryOverview({super.key, required this.stock, required this.lowCount});

  @override
  State<_InventoryOverview> createState() => _InventoryOverviewState();
}

class _InventoryOverviewState extends State<_InventoryOverview> {
  int? _selected;

  Widget _miniStat(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stock = widget.stock;
    final lowCount = widget.lowCount;

    // Weight distribution counts only items measured in kg, so bags / pieces
    // are never mixed into a "Kg" total.
    final kgByName = <String, double>{};
    for (final s in stock) {
      final u = s.unit.toLowerCase().trim();
      if ((u == 'kg' || u == 'kgs') && s.value > 0) {
        // FIX: Combine name and size to differentiate 'Broiler' and 'Broiler · BIG'
        final itemKey = (s.size != null && s.size!.isNotEmpty)
            ? '${s.name} · ${s.size}'
            : s.name;
        kgByName[itemKey] = (kgByName[itemKey] ?? 0) + s.value;
      }
    }
    // Fallback: if nothing is measured in kg (e.g. retail stock in birds /
    // pieces), chart the raw quantities so the donut still shows.
    var unitLabel = 'Kg';
    if (kgByName.isEmpty) {
      for (final s in stock) {
        if (s.value > 0) {
          final itemKey = (s.size != null && s.size!.isNotEmpty)
              ? '${s.name} · ${s.size}'
              : s.name;
          kgByName[itemKey] = (kgByName[itemKey] ?? 0) + s.value;
        }
      }
      final units = stock
          .where((s) => s.value > 0)
          .map((s) => s.unit.trim())
          .where((u) => u.isNotEmpty)
          .toSet();
      unitLabel = units.length == 1 ? units.first : 'Qty';
    }
    final totalKg = kgByName.values.fold<double>(0, (a, b) => a + b);
    final sorted = kgByName.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final segs = <_Seg>[
      for (final e in sorted.take(4)) 
        _Seg(
          e.key, 
          e.value, 
          AppColors.stockColor(e.key.split(' · ').first) // Use base name for color
        ),
    ];
    final otherKg = sorted.skip(4).fold<double>(0, (a, e) => a + e.value);
    if (otherKg > 0) segs.add(_Seg('Other', otherKg, const Color(0xFF9E9E9E)));

    final sel = (_selected != null && _selected! < segs.length) ? segs[_selected!] : null;
    final centerKg = sel?.kg ?? totalKg;
    final centerText = CountUpText.format(centerKg);

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (totalKg > 0)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 128,
                  height: 128,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, __) => CustomPaint(
                          size: const Size(128, 128),
                          painter: _DonutPainter(
                            segs: segs,
                            total: totalKg,
                            selected: _selected,
                            progress: v,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                centerText,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              sel != null ? '${sel.label} · $unitLabel' : '$unitLabel in stock',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    children: [
                      for (int i = 0; i < segs.length; i++)
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            onTap: () => setState(() => _selected = _selected == i ? null : i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                              decoration: BoxDecoration(
                                color: _selected == i
                                    ? segs[i].color.withValues(alpha: 0.12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(AppRadius.sm),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: segs[i].color,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      segs[i].label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${(segs[i].kg / totalKg * 100).round()}%',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          if (totalKg > 0) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.border.withValues(alpha: 0.7)),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              _miniStat('ITEMS', '${stock.length}', AppColors.textPrimary),
              _miniStat(
                'LOW STOCK',
                '$lowCount',
                lowCount > 0 ? AppColors.danger : AppColors.primary,
              ),
              _miniStat(
                'WELL STOCKED',
                '${stock.length - lowCount}',
                AppColors.primary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}