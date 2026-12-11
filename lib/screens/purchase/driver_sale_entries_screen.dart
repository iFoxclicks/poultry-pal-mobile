import 'package:flutter/material.dart';
import '../../models/driver_sale_models.dart';
import '../../models/models.dart' show Account;
import '../../services/data_services.dart' show AccountService;
import '../../services/api_client.dart';
import '../../services/driver_sale_service.dart';
import '../../services/wholesale_service.dart';
import '../wholesale/wholesale_forms.dart' show WholesaleAccountantFormPage;
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/slip_photos.dart';
import '../../widgets/geo_row.dart';

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _show(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

/// Wholesale deliveries reported by drivers.
///
/// Wholesale accountant (and admin): sees every entry in full, then either
/// rejects it or, once the delivery has been billed via the wholesale form,
/// marks it as accepted. Nothing here touches stock or accounts.
///
/// Payment-only entries are recorded into Receipts & Payments by picking the
/// account that received the money.
class DriverSaleEntriesScreen extends StatefulWidget {
  const DriverSaleEntriesScreen({super.key});

  @override
  State<DriverSaleEntriesScreen> createState() => _DriverSaleEntriesScreenState();
}

class _DriverSaleEntriesScreenState extends State<DriverSaleEntriesScreen> {
  List<DriverSaleDraft> _all = [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String _status = 'pending';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  String _msg(Object e, String fallback) => e is ApiException ? e.message : fallback;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final l = await DriverSaleService.loadForReview();
      if (mounted) setState(() => _all = l);
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e, 'Could not load driver deliveries'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Opens the Wholesale sales form pre-filled from this driver entry. Saving the bill
  /// there also marks the driver entry billed, so the new bill shows in the sales table.
  Future<void> _accept(DriverSaleDraft d) async {
    try {
      final res = await WholesaleService.load(mode: 'accountant');
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => WholesaleAccountantFormPage(
          mode: res.mode,
          options: res.options,
          history: res.entries,
          driverDraft: d,
        ),
      ));
      if (saved == true) _load();
    } catch (e) {
      if (mounted) _toast(_msg(e, 'Could not open the sales form'));
    }
  }

  /// Payment-only entry: pick the account that received the money; the server
  /// creates the receipt voucher (shows in Receipts & Payments).
  Future<void> _recordReceipt(DriverSaleDraft d) async {
    List<Account> accounts;
    try {
      accounts = await AccountService.getAccounts();
    } catch (e) {
      if (mounted) _toast(_msg(e, 'Could not load accounts'));
      return;
    }
    if (accounts.isEmpty) {
      if (mounted) _toast('No cash / bank account available');
      return;
    }
    if (!mounted) return;
    String? accountId = accounts.first.id;
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Record payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${d.customerName} · ₹${_qty(d.advanceAmount)}\n'
                  'A receipt voucher is created in Receipts & Payments and the customer\'s balance is reduced.'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: accountId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Received in account'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(value: a.id, child: Text(a.displayLabel)),
                ],
                onChanged: (v) => setD(() => accountId = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(labelText: 'Voucher ref (optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Record receipt')),
          ],
        ),
      ),
    );
    final bill = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true) return;
    try {
      final warning =
          await DriverSaleService.markEntered(d.id, billNo: bill, accountId: accountId);
      if (mounted) _toast(warning ?? 'Receipt recorded');
      _load();
    } catch (e) {
      if (mounted) _toast(_msg(e, 'Could not record receipt'));
    }
  }

  Future<void> _reject(DriverSaleDraft d) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this entry?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(d.isPayment
                ? '${d.customerName} · ₹${_qty(d.advanceAmount)} · ${d.driverName}\n'
                    'Nothing has been posted to accounts.'
                : '${d.customerName} · ${_qty(d.totalKg)} kg · ${d.driverName}\n'
                    'Nothing has been added to sales or stock.'),
            const SizedBox(height: 12),
            TextField(
                controller: ctrl,
                decoration: const InputDecoration(labelText: 'Reason (optional)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reject', style: TextStyle(color: AppColors.danger))),
        ],
      ),
    );
    final reason = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true) return;
    try {
      await DriverSaleService.reject(d.id, reason: reason);
      _load();
    } catch (e) {
      if (mounted) _toast(_msg(e, 'Could not reject entry'));
    }
  }

  Widget _row(String k, String v) => v.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 110,
                  child: Text(k,
                      style: const TextStyle(fontSize: 13, color: AppColors.textMuted))),
              Expanded(
                  child: Text(v,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
            ],
          ),
        );

  void _showDetail(DriverSaleDraft d) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (_, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          children: [
            Text(d.customerName,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _row('Date', _show(d.date)),
            if (d.isPayment) _row('Entry', 'Payment only (no sale)'),
            _row('Bill no', d.billNo),
            _row('DC no', d.dcNo),
            _row('Driver', d.driverName),
            _row('Vehicle', d.vehicleNo),
            _row('Notes', d.notes),
            const Divider(height: 28),
            if (!d.isPayment)
              const Text('Items', style: TextStyle(fontWeight: FontWeight.w800)),
            if (!d.isPayment) const SizedBox(height: 6),
            if (!d.isPayment)
              for (final it in d.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${it.itemName}${it.size.isNotEmpty ? ' (${it.size})' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        '${it.noOfTare > 0 ? '${_qty(it.noOfTare)} box · ' : ''}'
                        '${_qty(it.birds)} birds · ${_qty(it.kg)} kg'
                        '${it.loadWeight > 0 ? ' · load ${_qty(it.loadWeight)}' : ''}'
                        '${it.emptyWeight > 0 ? ' · empty ${_qty(it.emptyWeight)}' : ''}',
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.textSecondary),
                      ),
                      if (it.slipIds.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        SlipPhotoViewer(slipIds: it.slipIds),
                      ],
                    ],
                  ),
                ),
            if (!d.isPayment) const Divider(height: 28),
            if (!d.isPayment) _row('Total birds', _qty(d.totalBirds)),
            if (!d.isPayment) _row('Total weight', '${_qty(d.totalKg)} kg'),
            GeoRow(lat: d.geoLat, lng: d.geoLng, accuracy: d.geoAccuracy, mocked: d.geoMocked),
            if (!d.isPayment && d.deadAtCustomer > 0)
              _row('Dead at customer', _qty(d.deadAtCustomer)),
            if (d.slipIds.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('Weight slips', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              SlipPhotoViewer(slipIds: d.slipIds),
            ],
            if (d.advanceAmount > 0)
              _row(d.isPayment ? 'Payment received' : 'Advance received',
                  '₹${_qty(d.advanceAmount)}${d.advanceMode.isNotEmpty ? ' (${d.advanceMode})' : ''}'),
            if (d.isEntered) _row(d.isPayment ? 'Recorded as' : 'Billed as', d.resultBillNo),
            if (d.isRejected) _row('Rejected', d.rejectReason),
          ],
        ),
      ),
    );
  }

  Widget _statusPill(DriverSaleDraft d) {
    if (d.isEntered) {
      return StatusPill(
          label:
              '${d.isPayment ? 'Recorded' : 'Billed'}${d.resultBillNo.isNotEmpty ? ' · ${d.resultBillNo}' : ''}',
          fg: AppColors.primary,
          bg: AppColors.primaryLight);
    }
    if (d.isRejected) {
      return const StatusPill(label: 'Rejected', fg: AppColors.red, bg: AppColors.redLight);
    }
    if (!d.isPending) {
      return const StatusPill(label: 'Cancelled', fg: AppColors.textMuted, bg: AppColors.bgPage);
    }
    return StatusPill(
        label: d.isPayment ? 'Payment to record' : 'Awaiting billing',
        fg: AppColors.amber,
        bg: AppColors.amberLight);
  }

  Widget _card(DriverSaleDraft d) {
    return InkWell(
      onTap: () => _showDetail(d),
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: AppShadow.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(d.customerName,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              Text(d.isPayment ? '₹${_qty(d.advanceAmount)}' : '${_qty(d.totalKg)} kg',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 2),
            Text(
              d.isPayment
                  ? '${_show(d.date)} · Driver: ${d.driverName} · Payment received'
                      '${d.advanceMode.isNotEmpty ? ' (${d.advanceMode})' : ''}'
                  : '${_show(d.date)} · Driver: ${d.driverName} · ${_qty(d.totalBirds)} birds'
                      '${d.billNo.isNotEmpty ? ' · Bill ${d.billNo}' : ''}'
                      '${d.vehicleNo.isNotEmpty ? ' · ${d.vehicleNo}' : ''}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 6),
            if (!d.isPayment)
              for (final it in d.items)
                Text(
                  '${it.itemName}${it.size.isNotEmpty ? ' (${it.size})' : ''}: '
                  '${it.noOfTare > 0 ? '${_qty(it.noOfTare)} box, ' : ''}'
                  '${_qty(it.birds)} birds, ${_qty(it.kg)} kg',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _statusPill(d),
                const Text('Tap to view all',
                    style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              ],
            ),

            // Single row of actions so Reject + primary action line up.
            if (d.isPending) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () => _reject(d),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: const BorderSide(color: AppColors.danger),
                        textStyle:
                            const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      child: const Text('Reject'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 44,
                    // Payments have no items to bill — record the receipt.
                    // Normal deliveries go straight to the wholesale form,
                    // which creates the bill AND marks the entry billed.
                    child: d.isPayment
                        ? ElevatedButton(
                            onPressed: () => _recordReceipt(d),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              textStyle: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.md)),
                            ),
                            child: const Text('Record receipt'),
                          )
                        : FilledButton.icon(
                            onPressed: () => _accept(d),
                            icon: const Icon(Icons.receipt_long_rounded, size: 18),
                            label: const Text('Accept & create bill'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              textStyle: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(AppRadius.md)),
                            ),
                          ),
                  ),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _all.where((d) {
      if (_status == 'pending' && !d.isPending) return false;
      if (_status == 'closed' && d.isPending) return false;
      if (_query.trim().isEmpty) return true;
      return matchesQuery(_query,
          [d.customerName, d.billNo, d.dcNo, d.driverName, d.vehicleNo, d.date]);
    }).toList();
    final pending = _all.where((d) => d.isPending).length;

    Widget body;
    if (_loading && _all.isEmpty) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && _all.isEmpty) {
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SearchField(
              hint: 'Search customer, bill no or driver',
              onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _status,
            onChanged: (v) => setState(() => _status = v),
            options: [
              SegmentOption(value: 'pending', label: 'Pending ($pending)'),
              const SegmentOption(value: 'closed', label: 'Handled'),
              const SegmentOption(value: 'all', label: 'All'),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            const EmptyState(
              icon: Icons.storefront_outlined,
              message: 'No driver deliveries here',
              hint: 'Entries drivers send from the app appear here',
            )
          else
            for (final d in list) _card(d),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Driver deliveries')),
      body: body,
    );
  }
}