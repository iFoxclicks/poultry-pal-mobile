import 'package:flutter/material.dart';
import '../../models/driver_purchase_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_purchase_service.dart';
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

/// Purchases filled in by drivers.
///
/// Wholesale accountant (and admin): sees every entry in full, then
/// "Verify & enter" opens the normal Purchase form pre-filled; the purchase is
/// stored only when that form is saved. Entries can also be rejected.
class DriverEntriesScreen extends StatefulWidget {
  /// Opens the purchase form for [draft]; resolves when the form is closed.
  final Future<void> Function(DriverDraft draft)? onVerify;
  final bool isAdmin;
  const DriverEntriesScreen({
    super.key,
    this.onVerify,
    this.isAdmin = false,
  });

  @override
  State<DriverEntriesScreen> createState() => _DriverEntriesScreenState();
}

class _DriverEntriesScreenState extends State<DriverEntriesScreen> {
  List<DriverDraft> _all = [];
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
      final l = await DriverPurchaseService.loadForReview();
      if (mounted) setState(() => _all = l);
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e, 'Could not load driver entries'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verify(DriverDraft d) async {
    await widget.onVerify!(d);
    if (mounted) _load();
  }

  Future<void> _reject(DriverDraft d) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this entry?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${d.vendorName} · ${_qty(d.totalKg)} kg · ${d.driverName}\n'
                'Nothing has been added to stock or accounts.'),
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
      await DriverPurchaseService.reject(d.id, reason: reason);
      _load();
    } catch (e) {
      if (mounted) _toast(_msg(e, 'Could not reject entry'));
    }
  }

  // ── full view ────────────────────────────────────────────────────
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

  void _showDetail(DriverDraft d) {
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
            Text(d.vendorName,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            _row('Date', _show(d.date)),
            _row('Bill no', d.billNo),
            _row('Driver', d.driverName),
            _row('Vehicle', d.vehicleNo),
            _row('Farm', d.farm),
            _row('Supervisor', d.supervisor),
            _row('Branch', d.branchName),
            if (d.fromKm > 0 || d.toKm > 0)
              _row('Distance',
                  '${_qty(d.fromKm)} → ${_qty(d.toKm)} km (${_qty(d.totalKm)} km)'),
            _row('Notes', d.notes),
            const Divider(height: 28),
            const Text('Items', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            for (final it in d.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${it.itemName}${it.size.isNotEmpty ? ' (${it.size})' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      '${it.noOfTare > 0 ? '${_qty(it.noOfTare)} box · ' : ''}'
                      '${_qty(it.birds)} birds · ${_qty(it.kg)} kg'
                      '${it.loadWeight > 0 ? ' · load ${_qty(it.loadWeight)}' : ''}'
                      '${it.emptyWeight > 0 ? ' · empty ${_qty(it.emptyWeight)}' : ''}',
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                    if (it.slipIds.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      SlipPhotoViewer(slipIds: it.slipIds),
                    ],
                  ],
                ),
              ),
            const Divider(height: 28),
            _row('Total birds', _qty(d.totalBirds)),
            _row('Total weight', '${_qty(d.totalKg)} kg'),
            if (d.expenses.isNotEmpty) ...[
              const Divider(height: 28),
              const Text('Additional expenses',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final x in d.expenses) _row(x.head, '₹${_qty(x.amount)}'),
              _row('Total expenses', '₹${_qty(d.totalExpenses)}'),
            ],
            GeoRow(lat: d.geoLat, lng: d.geoLng, accuracy: d.geoAccuracy, mocked: d.geoMocked),
            if (d.deadAtFarm > 0 || d.deadInTransit > 0) ...[
              const Divider(height: 28),
              const Text('Dead birds', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              _row('At farm', _qty(d.deadAtFarm)),
              _row('In transit', _qty(d.deadInTransit)),
            ],

            // Odometer photos & weight slips, kept separate for clarity.
            if (d.odoStartId.isNotEmpty || d.odoEndId.isNotEmpty || d.slipIds.isNotEmpty) ...[
              const Divider(height: 28),
              const Text('Photos & Slips', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),

              if (d.odoStartId.isNotEmpty || d.odoEndId.isNotEmpty) ...[
                const Text('Odometer Photos',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.textSecondary)),
                const SizedBox(height: 6),
                SlipPhotoViewer(
                    slipIds: const [], odoStartId: d.odoStartId, odoEndId: d.odoEndId),
                const SizedBox(height: 16),
              ],

              if (d.slipIds.isNotEmpty) ...[
                const Text('Weight Slips',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: AppColors.textSecondary)),
                const SizedBox(height: 6),
                SlipPhotoViewer(slipIds: d.slipIds),
              ],
            ],

            // Legacy data support: entries received at shop before this screen
            // stopped offering "Confirm received" still render correctly.
            if (d.isReceived) ...[
              const Divider(height: 28),
              const Text('Received at shop', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              _row('Birds', _qty(d.receivedBirds)),
              _row('Weight', '${_qty(d.receivedKg)} kg'),
              if (d.shrinkagePct != 0)
                _row('Shrinkage',
                    '${_qty(d.shrinkageKg)} kg (${d.shrinkagePct.toStringAsFixed(2)}%)'),
              _row('Confirmed by', d.receivedByName),
              _row('Note', d.receivedNote),
            ],
            if (d.isRejected) _row('Rejected', d.rejectReason),
          ],
        ),
      ),
    );
  }

  Widget _statusPill(DriverDraft d) {
    if (d.isVerified) {
      return StatusPill(
          label: d.resultBillNo.isNotEmpty ? 'Verified · ${d.resultBillNo}' : 'Verified',
          fg: AppColors.primary,
          bg: AppColors.primaryLight);
    }
    if (d.isRejected) {
      return const StatusPill(label: 'Rejected', fg: AppColors.red, bg: AppColors.redLight);
    }
    if (!d.isPending) {
      return const StatusPill(label: 'Cancelled', fg: AppColors.textMuted, bg: AppColors.bgPage);
    }
    return const StatusPill(
        label: 'Awaiting verification',
        fg: AppColors.amber,
        bg: AppColors.amberLight);
  }

  Widget _card(DriverDraft d) {
    final canVerify = widget.onVerify != null;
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
                child: Text(d.vendorName,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              Text('${_qty(d.totalKg)} kg', style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 2),
            Text(
              '${_show(d.date)} · Driver: ${d.driverName} · ${_qty(d.totalBirds)} birds'
              '${d.billNo.isNotEmpty ? ' · Bill ${d.billNo}' : ''}'
              '${d.vehicleNo.isNotEmpty ? ' · ${d.vehicleNo}' : ''}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 6),
            for (final it in d.items)
              Text(
                '${it.itemName}${it.size.isNotEmpty ? ' (${it.size})' : ''}: '
                '${it.noOfTare > 0 ? '${_qty(it.noOfTare)} box, ' : ''}'
                '${_qty(it.birds)} birds, ${_qty(it.kg)} kg',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
            if (d.isReceived)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Received: ${_qty(d.receivedBirds)} birds, ${_qty(d.receivedKg)} kg'
                  '${d.receivedByName.isNotEmpty ? ' (${d.receivedByName})' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.primary),
                ),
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
                    child: ElevatedButton(
                      onPressed: canVerify ? () => _verify(d) : null,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle:
                            const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md)),
                      ),
                      child: const Text('Verify & enter'),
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
      switch (_status) {
        case 'pending':
          if (!d.isPending) return false;
          break;
        case 'closed':
          if (d.isPending) return false;
          break;
      }
      if (_query.trim().isEmpty) return true;
      return matchesQuery(_query,
          [d.vendorName, d.billNo, d.driverName, d.vehicleNo, d.farm, d.date]);
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Driver entries')),
      body: _loading && _all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshableList(
              onRefresh: _load,
              children: [
                SearchField(
                    hint: 'Search vendor, driver or vehicle',
                    onChanged: (v) => setState(() => _query = v)),
                const SizedBox(height: 10),
                FilterChipRow<String>(
                  value: _status,
                  onChanged: (v) => setState(() => _status = v),
                  options: const [
                    SegmentOption(value: 'pending', label: 'Pending'),
                    SegmentOption(value: 'closed', label: 'Closed'),
                  ],
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  EmptyState(icon: Icons.error_outline_rounded, message: _error!)
                else if (list.isEmpty)
                  const EmptyState(
                      icon: Icons.local_shipping_outlined,
                      message: 'No driver entries here',
                      hint: 'Entries from drivers appear when they submit')
                else
                  for (final d in list) _card(d),
              ],
            ),
    );
  }
}