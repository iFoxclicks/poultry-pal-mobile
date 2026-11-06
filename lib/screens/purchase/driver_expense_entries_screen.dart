import 'package:flutter/material.dart';
import '../../models/driver_expense_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_expense_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/receipt_widgets.dart';

String _money(double v) =>
    '₹${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';

String _show(String raw) {
  final d = DateTime.tryParse(raw) ?? parseAppDate(raw);
  if (d == null) return raw;
  return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
}

/// Trip expenses reported by drivers (wholesale accountant / admin).
///
/// "Add to purchase" opens the normal Purchase form with the selected expenses
/// already in Extra Expenses; they are closed (linked to that purchase) only when
/// the form is saved, and the purchase's normal expense sync posts them to
/// wholesale expenditure — so nothing is recorded twice.
class DriverExpenseEntriesScreen extends StatefulWidget {
  /// Opens the purchase form with [expenses]; resolves when the form is closed.
  final Future<void> Function(List<DriverExpense> expenses)? onAdd;

  /// Wording of the add button: 'purchase' (Purchase page) or 'expenditure' (Expenditure page).
  final String addTarget;
  const DriverExpenseEntriesScreen({super.key, this.onAdd, this.addTarget = 'purchase'});

  @override
  State<DriverExpenseEntriesScreen> createState() => _DriverExpenseEntriesScreenState();
}

class _DriverExpenseEntriesScreenState extends State<DriverExpenseEntriesScreen> {
  List<DriverExpense> _all = [];
  bool _loading = true;
  String? _error;
  String _query = '';
  String _status = 'pending';
  final Set<String> _selected = {};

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
      final l = await DriverExpenseService.loadForReview();
      if (mounted) {
        setState(() {
          _all = l;
          _selected.removeWhere((id) => !l.any((e) => e.id == id && e.isPending));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e, 'Could not load driver expenses'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add(List<DriverExpense> list) async {
    if (list.isEmpty || widget.onAdd == null) return;
    await widget.onAdd!(list);
    if (mounted) _load();
  }

  Future<void> _reject(DriverExpense e) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this expense?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${e.head} · ${_money(e.amount)} · ${e.driverName}\n'
                'Nothing was recorded, so nothing needs to be undone. '
                'The driver will see your reason.'),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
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
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true) return;
    try {
      await DriverExpenseService.reject(e.id, reason: text);
      _load();
    } catch (err) {
      if (mounted) _toast(_msg(err, 'Could not reject'));
    }
  }

  (String, Color, Color) _pill(DriverExpense e) {
    switch (e.status) {
      case 'added':
        return (e.resultBillNo.isNotEmpty ? 'Added · ${e.resultBillNo}' : 'Added',
            AppColors.primary, AppColors.primaryLight);
      case 'rejected':
        return ('Rejected', AppColors.red, AppColors.redLight);
      case 'cancelled':
        return ('Cancelled', AppColors.textMuted, AppColors.bgPage);
      default:
        return ('Pending', AppColors.amber, AppColors.amberLight);
    }
  }

  Widget _tile(DriverExpense e) {
    final p = _pill(e);
    return Container(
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (e.isPending)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: _selected.contains(e.id),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _selected.add(e.id);
                        } else {
                          _selected.remove(e.id);
                        }
                      }),
                    ),
                  ),
                ),
              Expanded(
                child: Text(e.head,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              Text(_money(e.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${_show(e.date)} · Driver: ${e.driverName.isEmpty ? '—' : e.driverName}'
            '${e.vehicleNo.isNotEmpty ? ' · ${e.vehicleNo}' : ''}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          if (e.vendorName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Trip: ${e.vendorName}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            ),
          if (e.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('“${e.notes}”',
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontStyle: FontStyle.italic,
                      color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: StatusPill(
                    label: e.isPending ? 'Awaiting ${widget.addTarget}' : p.$1,
                    fg: p.$2,
                    bg: p.$3),
              ),
              if (e.hasReceipt) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => showReceiptViewer(context, e.id, e.receiptIds,
                      title: '${e.head} · ${_money(e.amount)}'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.receipt_long_outlined, size: 16),
                  label: Text(e.receiptCount > 1 ? 'View receipts (${e.receiptCount})' : 'View receipt'),
                ),
              ],
            ],
          ),
          if (e.isPending) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    onPressed: () => _reject(e),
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
                    onPressed: widget.onAdd == null ? null : () => _add([e]),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      textStyle:
                          const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppRadius.md)),
                    ),
                    child: Text('Add to ${widget.addTarget}'),
                  ),
                ),
              ),
            ]),
          ],
          if (e.isRejected && e.rejectReason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Reason: ${e.rejectReason}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.red)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _all.where((e) {
      if (_status != 'all' && e.status != _status) return false;
      if (_query.trim().isEmpty) return true;
      return matchesQuery(_query,
          [e.head, e.driverName, e.vehicleNo, e.vendorName, e.notes, e.date, e.status]);
    }).toList();
    final picked = _all.where((e) => _selected.contains(e.id) && e.isPending).toList();
    final pickedTotal = picked.fold<double>(0, (s, e) => s + e.amount);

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
        padding: EdgeInsets.fromLTRB(16, 8, 16, picked.length > 1 ? 96 : 28),
        children: [
          SearchField(
              hint: 'Search head, driver, vehicle or trip',
              onChanged: (v) => setState(() => _query = v)),
          const SizedBox(height: 10),
          FilterChipRow<String>(
            value: _status,
            onChanged: (v) => setState(() => _status = v),
            options: const [
              SegmentOption(value: 'pending', label: 'Pending'),
              SegmentOption(value: 'added', label: 'Added'),
              SegmentOption(value: 'rejected', label: 'Rejected'),
              SegmentOption(value: 'all', label: 'All'),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            const EmptyState(
              icon: Icons.local_gas_station_outlined,
              message: 'No driver expenses here',
              hint: 'Expenses drivers report show up here',
            )
          else
            for (final e in list) _tile(e),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Driver expenses')),
      body: body,
      bottomNavigationBar: picked.length > 1 && widget.onAdd != null
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: () => _add(picked),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(
                      'Add ${picked.length} selected (${_money(pickedTotal)}) to ${widget.addTarget}'),
                ),
              ),
            )
          : null,
    );
  }
}