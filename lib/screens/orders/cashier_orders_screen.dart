import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../services/wholesale_service.dart';
import '../wholesale/wholesale_forms.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

({String label, Color fg, Color bg}) orderStatusStyle(String status) {
  switch (status) {
    case 'accepted':
      return (label: 'Accepted', fg: AppColors.blue, bg: AppColors.blueLight);
    case 'ready':
      return (label: 'Ready', fg: AppColors.teal, bg: AppColors.tealLight);
    case 'completed':
      return (label: 'Completed', fg: AppColors.primary, bg: AppColors.primaryLight);
    case 'rejected':
      return (label: 'Rejected', fg: AppColors.red, bg: AppColors.redLight);
    case 'cancelled':
      return (label: 'Cancelled', fg: AppColors.textMuted, bg: AppColors.bgPage);
    default:
      return (label: 'Pending', fg: AppColors.amber, bg: AppColors.amberLight);
  }
}

/// One order: customer, every line (bird type / size / cut / count / kg),
/// totals, and optional action buttons. Used by both cashier and customer.
class OrderCard extends StatelessWidget {
  final CustomerOrder order;
  final bool showCustomer;
  final List<Widget> actions;

  const OrderCard({
    super.key,
    required this.order,
    this.showCustomer = false,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final st = orderStatusStyle(order.status);
    final when = order.createdAt == null
        ? ''
        : DateFormat('d MMM, h:mm a').format(order.createdAt!);

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  showCustomer ? order.customerName : order.orderNo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
              StatusPill(label: st.label, fg: st.fg, bg: st.bg),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            showCustomer
                ? '${order.orderNo}  ·  $when${order.customerPhone != null ? '  ·  ${order.customerPhone}' : ''}'
                : when,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const Divider(height: 20),
          for (final i in order.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '${i.itemName != null ? '${i.itemName}  ·  ' : ''}${i.birdType}${i.size != null ? ' ${i.size}' : ''}${i.cut.isNotEmpty ? '  ·  ${i.cut}' : ''}',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    [
                      if (i.birds > 0) '${i.birds} birds',
                      if (i.kg > 0) '${_kg(i.kg)} kg',
                      if (i.boxes > 0) '${i.boxes} box',
                    ].join('  ·  '),
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Text(
            'Total: ${[
              if (order.totalBirds > 0) '${order.totalBirds} birds',
              if (order.totalKg > 0 || order.totalBirds == 0) '${_kg(order.totalKg)} kg',
              if (order.totalBoxes > 0) '${order.totalBoxes} box',
            ].join('  ·  ')}',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          if (order.note != null) ...[
            const SizedBox(height: 6),
            Text('Note: ${order.note}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ],
          if (order.staffNote != null) ...[
            const SizedBox(height: 4),
            Text('Shop: ${order.staffNote}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: actions),
          ],
        ],
      ),
    );
  }

  static String _kg(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// Bell for the dashboard header: badge = pending customer orders.
class OrdersBell extends StatefulWidget {
  const OrdersBell({super.key});

  @override
  State<OrdersBell> createState() => _OrdersBellState();
}

class _OrdersBellState extends State<OrdersBell> {
  int _pending = 0;
  StreamSubscription<RemoteMessage>? _sub;

  @override
  void initState() {
    super.initState();
    _refresh();
    // A push arriving while the app is open updates the badge instantly.
    _sub = FirebaseMessaging.onMessage.listen((_) => _refresh());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final list = await OrderService.getOrders(status: 'pending');
      if (mounted) setState(() => _pending = list.length);
    } catch (_) {
      // Badge is best-effort.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () async {
          await Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const CashierOrdersScreen()));
          _refresh();
        },
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.notifications_outlined, size: 22, color: AppColors.textPrimary),
              if (_pending > 0)
                Positioned(
                  top: 5,
                  right: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppColors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _pending > 99 ? '99+' : '$_pending',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cashier's notification list of customer orders.
class CashierOrdersScreen extends StatefulWidget {
  const CashierOrdersScreen({super.key});

  @override
  State<CashierOrdersScreen> createState() => _CashierOrdersScreenState();
}

class _CashierOrdersScreenState extends State<CashierOrdersScreen> {
  List<CustomerOrder> _orders = [];
  bool _loading = true;
  String? _error;
  bool _pendingOnly = true;
  StreamSubscription<RemoteMessage>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = FirebaseMessaging.onMessage.listen((_) => _load(silent: true));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final list = await OrderService.getOrders();
      if (mounted) setState(() { _orders = list; _error = null; });
    } catch (_) {
      if (mounted && !silent) setState(() => _error = 'Could not load orders');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _set(CustomerOrder o, String status) async {
    try {
      await OrderService.setStatus(o.id, status);
      await _load(silent: true);
      if (status == 'accepted' && o.channel != 'wholesale' && mounted) {
        await _openInvoice(o);
      }
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not update order')));
      }
    }
  }

  /// Opens the wholesale sale form prefilled from the order; saving the
  /// invoice there marks the order delivered.
  Future<void> _openInvoice(CustomerOrder o) async {
    try {
      final res = await WholesaleService.load();
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) =>
            WholesaleCashierFormPage(mode: 'cashier', options: res.options, order: o),
      ));
      if (saved == true) await _load(silent: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Could not open the invoice form')));
      }
    }
  }

  List<Widget> _actionsFor(CustomerOrder o) {
    Widget btn(String label, String status, {bool primary = true}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: primary
                ? FilledButton(onPressed: () => _set(o, status), child: Text(label))
                : OutlinedButton(
                    onPressed: () => _set(o, status),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    child: Text(label),
                  ),
          ),
        );
    switch (o.status) {
      case 'pending':
        return [btn('Accept', 'accepted'), btn('Reject', 'rejected', primary: false)];
      case 'accepted':
        return [
          if (o.channel != 'wholesale')
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                    onPressed: () => _openInvoice(o), child: const Text('Create invoice')),
              ),
            ),
          btn('Mark ready', 'ready', primary: o.channel == 'wholesale'),
        ];
      case 'ready':
        return [
          if (o.channel != 'wholesale')
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton(
                    onPressed: () => _openInvoice(o), child: const Text('Create invoice')),
              ),
            ),
          btn('Mark completed', 'completed', primary: o.channel == 'wholesale'),
        ];
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown =
        _pendingOnly ? _orders.where((o) => o.status == 'pending').toList() : _orders;

    return Scaffold(
      appBar: AppBar(title: const Text('Customer Orders')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Pending'),
                  selected: _pendingOnly,
                  onSelected: (_) => setState(() => _pendingOnly = true),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('All'),
                  selected: !_pendingOnly,
                  onSelected: (_) => setState(() => _pendingOnly = false),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!))
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: shown.isEmpty
                            ? ListView(children: const [
                                EmptyState(
                                  icon: Icons.notifications_none_rounded,
                                  message: 'No orders here',
                                  hint: 'New customer orders will appear here',
                                ),
                              ])
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                                itemCount: shown.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 12),
                                itemBuilder: (_, i) => OrderCard(
                                  order: shown[i],
                                  showCustomer: true,
                                  actions: _actionsFor(shown[i]),
                                ),
                              ),
                      ),
          ),
        ],
      ),
    );
  }
}