import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/driver_sale_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../services/driver_sale_service.dart';
import '../../services/offline_queue.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../attendance/self_attendance_screen.dart';
import '../auth/login_screen.dart';

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _show(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

bool _sameDay(String raw, DateTime day) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  return d != null &&
      d.year == day.year &&
      d.month == day.month &&
      d.day == day.day;
}

String _hhmm(dynamic v) {
  if (v == null) return '';
  final s = v.toString();
  if (s.isEmpty) return '';
  final d = DateTime.tryParse(s);
  if (d != null) {
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
  return s.length >= 5 ? s.substring(0, 5) : s;
}

/// One bill = one load; several customer deliveries can share a bill no, and
/// mortality is stored per bill (same as the web wholesale page).
class _Bill {
  final String billNo;
  final List<DriverSaleDraft> rows;
  _Bill(this.billNo, this.rows);

  DriverSaleDraft get anchor => rows.first;
  String get date => rows
      .map((r) => r.date)
      .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  String get customers {
    final names =
        rows.map((r) => r.customerName).where((n) => n.isNotEmpty).toSet();
    return names.length > 2
        ? '${names.take(2).join(', ')} +${names.length - 2}'
        : names.join(', ');
  }

  double get birds => rows.fold(0, (s, r) => s + r.totalBirds);
  double get kg => rows.fold(0, (s, r) => s + r.totalKg);
  double get dead => rows.fold(0, (m, r) => r.mortality > m ? r.mortality : m);
  double get deadKg =>
      rows.fold(0, (m, r) => r.mortalityWeight > m ? r.mortalityWeight : m);
  bool get hasMortality => dead > 0 || deadKg > 0;
  bool get billed => rows.every((r) => r.isEntered);
}

String _err(Object e, String fallback) =>
    e is ApiException ? e.message : fallback;

/// Driver Dashboard — replaces the old Attendance tab. Shows today's
/// attendance status (tap to check in / out), then the driver's sales with
/// their bill no. Dead birds (count + weight) are entered per bill here and
/// saved against that bill no on the server (mobile + web wholesale pages).
class DriverDashboardScreen extends StatefulWidget {
  /// Fired by the home screen each time the driver comes back to this tab, so a
  /// sale saved on the Sales tab shows up here without a manual refresh.
  final Listenable? refresh;
  const DriverDashboardScreen({super.key, this.refresh});

  @override
  State<DriverDashboardScreen> createState() => _DriverDashboardScreenState();
}

class _DriverDashboardScreenState extends State<DriverDashboardScreen> {
  DriverSaleList? _sales;
  Map<String, dynamic>? _att;
  bool _loading = true;
  String? _error;
  bool _todayOnly = true;

  int _lastPending = 0;

  @override
  void initState() {
    super.initState();
    _load();
    widget.refresh?.addListener(_reload);
    _lastPending = OfflineQueue.pending.value;
    OfflineQueue.pending.addListener(_onQueueChanged);
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    OfflineQueue.pending.removeListener(_onQueueChanged);
    super.dispose();
  }

  void _reload() {
    if (mounted && !_loading) _load();
  }

  // An offline sale finished syncing -> it is on the server now, so reload the list.
  void _onQueueChanged() {
    final now = OfflineQueue.pending.value;
    if (now < _lastPending) _reload();
    _lastPending = now;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    // Attendance is a side card: if it fails the sales list still loads.
    try {
      final a = await SelfAttendanceService.today();
      if (mounted) _att = a;
    } catch (_) {}
    try {
      final s = await DriverSaleService.loadMine();
      if (mounted) _sales = s;
    } catch (e) {
      if (mounted) _error = _err(e, 'Could not load your sales');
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

  Future<void> _openAttendance() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SelfAttendanceScreen()));
    _load(); // refresh the status card after punching
  }

  /// Sales only (not payment-only entries), not cancelled / rejected.
  List<_Bill> get _bills {
    final all = _sales?.drafts ?? const <DriverSaleDraft>[];
    final now = DateTime.now();
    final groups = <String, List<DriverSaleDraft>>{};
    for (final d in all) {
      if (d.isPayment || d.status == 'cancelled' || d.isRejected) continue;
      if (_todayOnly && !_sameDay(d.date, now)) continue;
      final key = d.displayBillNo.isEmpty ? 'id:${d.id}' : d.displayBillNo;
      groups.putIfAbsent(key, () => []).add(d);
    }
    final list = [
      for (final e in groups.entries)
        _Bill(e.value.first.displayBillNo, e.value)
    ];
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  int _billRowsUpdated = 0;

  Future<void> _mortality(_Bill e) async {
    final birdsC =
        TextEditingController(text: e.dead > 0 ? _qty(e.dead) : '');
    final kgC = TextEditingController(text: e.deadKg > 0 ? _qty(e.deadKg) : '');
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        bool busy = false;
        String? err;
        return StatefulBuilder(builder: (ctx, setSt) {
          Future<void> save() async {
            final birds = double.tryParse(birdsC.text.trim()) ?? 0;
            final kg = double.tryParse(kgC.text.trim()) ?? 0;
            if (birds < 0 || kg < 0) {
              setSt(() => err = 'Values cannot be negative.');
              return;
            }
            if (birds == 0 && kg == 0 && !e.hasMortality) {
              setSt(() => err = 'Enter dead bird count or weight.');
              return;
            }
            setSt(() {
              busy = true;
              err = null;
            });
            try {
              _billRowsUpdated = await DriverSaleService.setMortality(
                  e.anchor.id, e.billNo, birds, kg);
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (x) {
              setSt(() {
                busy = false;
                err = _err(x, 'Could not save mortality');
              });
            }
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
                20, 4, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Record Mortality · Bill ${e.billNo.isEmpty ? '—' : e.billNo}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    const Icon(Icons.person_outline_rounded,
                        size: 14, color: AppColors.primaryDark),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(e.customers,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 6),
                    Text('${_qty(e.birds)} birds · ${_qty(e.kg)} kg',
                        style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(height: 16),
                const Text('Dead birds',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                TextField(
                  controller: birdsC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: false),
                  decoration: InputDecoration(
                    hintText: 'e.g. 5',
                    prefixIcon: const Icon(Icons.egg_outlined, size: 20),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Total weight (kg)',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                TextField(
                  controller: kgC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    hintText: 'e.g. 7.5',
                    prefixIcon: const Icon(Icons.scale_rounded, size: 20),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(err!,
                        style: const TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : save,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save_rounded),
                    label: const Text('Save Mortality'),
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                ),
              ],
            ),
          );
        });
      },
    );
    birdsC.dispose();
    kgC.dispose();
    if (saved == true) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_billRowsUpdated > 0
              ? 'Mortality saved to Bill ${e.billNo}'
              : 'Saved on your entry. Bill ${e.billNo} is not billed yet — it will be added when the accountant bills it.')));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bills = _bills;
    final totBirds = bills.fold<double>(0, (s, d) => s + d.birds);
    final totKg = bills.fold<double>(0, (s, d) => s + d.kg);
    final totDead = bills.fold<double>(0, (s, d) => s + d.dead);
    final totDeadKg = bills.fold<double>(0, (s, d) => s + d.deadKg);

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _attendanceCard(),
            const SizedBox(height: 14),
            _summaryCard(bills.length, totBirds, totKg, totDead, totDeadKg),
            const SizedBox(height: 20),
            _salesHeader(),
            const SizedBox(height: 12),
            if (_loading && _sales == null)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _sales == null)
              _errorCard()
            else if (bills.isEmpty)
              _emptyState()
            else
              for (final b in bills) ...[
                _billCard(b),
                const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }

  // ─────────────────── 1. Attendance card (green, button on right) ───────────────────

  Widget _attendanceCard() {
    final emp = _att?['employee'] as Map<String, dynamic>?;
    final rec = _att?['record'] as Map<String, dynamic>?;
    final inTime = _hhmm(rec?['checkIn']);
    final outTime = _hhmm(rec?['checkOut']);
    final inDone = inTime.isNotEmpty;
    final outDone = outTime.isNotEmpty;

    final String status;
    final String action;
    final Color color;
    final IconData icon;
    if (!inDone) {
      status = 'Not checked in yet';
      action = 'Check In';
      color = AppColors.primary;
      icon = Icons.login_rounded;
    } else if (!outDone) {
      status = 'Checked in at $inTime';
      action = 'Check Out';
      color = AppColors.primaryDark;
      icon = Icons.logout_rounded;
    } else {
      status = 'In at $inTime · Out at $outTime';
      action = 'View';
      color = AppColors.primary;
      icon = Icons.check_circle_rounded;
    }

    return AppCard(
      onTap: _openAttendance,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.fingerprint_rounded, color: color, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (emp?['name'] ?? 'My attendance').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: color,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _openAttendance,
            icon: Icon(icon, size: 18),
            label: Text(action),
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              minimumSize: const Size(0, 44),
              textStyle: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────── 2. Summary card (green) ───────────────────

  Widget _summaryCard(
      int bills, double birds, double kg, double dead, double deadKg) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _summaryItem(
                    'Bills', '$bills', Icons.receipt_long_rounded),
              ),
              _summaryDivider(),
              Expanded(
                child: _summaryItem('Birds', _qty(birds), Icons.egg_rounded),
              ),
              _summaryDivider(),
              Expanded(
                child: _summaryItem(
                    'Weight', '${_qty(kg)} kg', Icons.scale_rounded),
              ),
            ],
          ),
          if (dead > 0 || deadKg > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.danger.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                const Icon(Icons.heart_broken_rounded,
                    color: AppColors.danger, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mortality: ${_qty(dead)} birds · ${_qty(deadKg)} kg',
                    style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                        fontSize: 13),
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: AppColors.primary, size: 22),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _summaryDivider() => Container(
        width: 1,
        height: 44,
        color: AppColors.primary.withOpacity(0.15),
        margin: const EdgeInsets.symmetric(horizontal: 4),
      );

  // ─────────────────── 3. Sales header + filter ───────────────────

  Widget _salesHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text('Your Sales',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              _filterChip('Today', _todayOnly),
              _filterChip('All', !_todayOnly),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String label, bool selected) {
    return GestureDetector(
      onTap: () => setState(() => _todayOnly = label == 'Today'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  // ─────────────────── 4. Bill card ───────────────────

  Widget _billCard(_Bill b) {
    final billNo = b.billNo.isEmpty ? '—' : b.billNo;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text('Bill $billNo',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            StatusPill(
              label: b.billed ? 'Billed' : 'Pending',
              fg: b.billed ? AppColors.primaryDark : AppColors.amber,
              bg: b.billed ? AppColors.primaryLight : AppColors.amberLight,
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.person_outline_rounded,
                size: 14, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                b.customers.isEmpty ? 'No customer' : b.customers,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const Icon(Icons.calendar_today_rounded,
                size: 13, color: AppColors.textSecondary),
            const SizedBox(width: 4),
            Text(_show(b.date),
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary)),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(children: [
              _miniStat(_qty(b.birds), 'Birds', Icons.egg_rounded),
              const SizedBox(width: 12),
              Container(
                  width: 1,
                  height: 24,
                  color: AppColors.primary.withOpacity(0.15)),
              const SizedBox(width: 12),
              _miniStat('${_qty(b.kg)} kg', 'Weight', Icons.scale_rounded),
            ]),
          ),
          const SizedBox(height: 10),
          if (b.hasMortality)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.danger.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: AppColors.danger.withOpacity(0.25)),
              ),
              child: Row(children: [
                const Icon(Icons.heart_broken_rounded,
                    size: 16, color: AppColors.danger),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_qty(b.dead)} birds · ${_qty(b.deadKg)} kg dead',
                    style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                        fontSize: 13),
                  ),
                ),
                TextButton(
                  onPressed: () => _mortality(b),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Edit'),
                ),
              ]),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _mortality(b),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add mortality'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: BorderSide(color: AppColors.primary.withOpacity(0.4)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  textStyle: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _miniStat(String value, String label, IconData icon) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.primary),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 13.5)),
            Text(label,
                style: const TextStyle(
                    fontSize: 10, color: AppColors.textMuted)),
          ],
        ),
      ],
    );
  }

  // ─────────────────── 5. Empty & Error states ───────────────────

  Widget _emptyState() {
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 40),
          child: EmptyState(
            icon: Icons.receipt_long_outlined,
            message: 'No sales yet',
            hint:
                'Sales you enter in the Sales tab show here with their bill no.',
          ),
        ),
        if (_todayOnly)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton(
              onPressed: () => setState(() => _todayOnly = false),
              style: TextButton.styleFrom(foregroundColor: AppColors.primary),
              child: const Text('Show all sales'),
            ),
          ),
      ],
    );
  }

  Widget _errorCard() {
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.danger.withOpacity(0.10),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.error_outline_rounded,
                color: AppColors.danger, size: 26),
          ),
          const SizedBox(height: 12),
          Text(_error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry'),
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
          ),
        ]),
      ),
    );
  }
}