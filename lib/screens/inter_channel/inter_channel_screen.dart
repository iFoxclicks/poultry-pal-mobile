import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/inter_channel_models.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../services/inter_channel_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
String _kg(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

/// Dashboard header bell. Badge = entries from the other channel waiting for
/// this desk to accept. Polls every 30s (same as web) and on return.
class InterChannelBell extends StatefulWidget {
  const InterChannelBell({super.key});

  @override
  State<InterChannelBell> createState() => _InterChannelBellState();
}

class _InterChannelBellState extends State<InterChannelBell> {
  int _pending = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final list = await InterChannelService.getDrafts();
      if (mounted) setState(() => _pending = list.where((d) => d.isPending).length);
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
              .push(MaterialPageRoute(builder: (_) => const InterChannelScreen()));
          _refresh();
        },
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(Icons.swap_horiz_rounded,
                  size: 22, color: _pending > 0 ? AppColors.primary : AppColors.textPrimary),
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

/// Pending list: retail cashier sees wholesale sales to add as purchases,
/// wholesale accountant sees retail purchases to add as wholesale sales.
class InterChannelScreen extends StatefulWidget {
  const InterChannelScreen({super.key});

  @override
  State<InterChannelScreen> createState() => _InterChannelScreenState();
}

class _InterChannelScreenState extends State<InterChannelScreen> {
  List<InterChannelDraft> _drafts = [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final list = await InterChannelService.getDrafts();
      if (mounted) setState(() { _drafts = list; _error = null; });
    } on ApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !silent) setState(() => _error = 'Could not load entries');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _accept(InterChannelDraft d) async {
    final result = await showModalBottomSheet<_AcceptResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (_) => _AcceptSheet(draft: d),
    );
    if (result == null) return;
    if (mounted) setState(() => _busyId = d.id);
    try {
      final inv = await InterChannelService.accept(d.id,
          accountId: result.accountId, invoice: result.invoice);
      _snack(d.isWholesaleToRetail
          ? 'Added to your purchases${inv != null ? ' as $inv' : ''}'
          : 'Added to your wholesale sales${inv != null ? ' as $inv' : ''}');
      await _load(silent: true);
    } on ApiException catch (e) {
      _snack(e.message);
      await _load(silent: true);
    } catch (_) {
      _snack('Could not accept this entry');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _reject(InterChannelDraft d) async {
    final ctrl = TextEditingController();
    final other = d.isWholesaleToRetail ? 'wholesale' : 'retail';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this entry?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '#${d.sourceRef.isEmpty ? '—' : d.sourceRef} · ${_inr.format(d.amount)}. '
              'Nothing will be added to your records. The $other side can edit '
              'their entry and it will come back for confirmation.',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(hintText: 'Reason (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reject', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    final reason = ctrl.text;
    ctrl.dispose();
    if (ok != true) return;
    if (mounted) setState(() => _busyId = d.id);
    try {
      await InterChannelService.reject(d.id, reason: reason);
      _snack('Entry rejected');
      await _load(silent: true);
    } on ApiException catch (e) {
      _snack(e.message);
      await _load(silent: true);
    } catch (_) {
      _snack('Could not reject this entry');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final canAct = user?.isAdmin == true || user?.isCashier == true || user?.isAccountant == true;
    final pending = _drafts.where((d) => d.isPending).toList();
    final recent = _drafts.where((d) => !d.isPending).take(10).toList();

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Pending from other channel')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(child: Text(_error!)),
                    ),
                  ])
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (pending.isEmpty)
                        const EmptyState(
                          icon: Icons.swap_horiz_rounded,
                          message: 'Nothing pending right now',
                          hint: 'Entries from the other channel will appear here.',
                        ),
                      for (final d in pending)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _DraftCard(
                            draft: d,
                            busy: _busyId == d.id,
                            onAccept: canAct ? () => _accept(d) : null,
                            onReject: canAct ? () => _reject(d) : null,
                          ),
                        ),
                      if (recent.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const SectionLabel('Recent'),
                        const SizedBox(height: 8),
                        for (final d in recent)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '#${d.sourceRef.isEmpty ? '—' : d.sourceRef}  ·  ${d.date}  ·  ${_inr.format(d.amount)}',
                                    style: const TextStyle(
                                        fontSize: 12.5, color: AppColors.textSecondary),
                                  ),
                                ),
                                StatusPill(
                                  label: d.status[0].toUpperCase() + d.status.substring(1),
                                  fg: d.status == 'accepted'
                                      ? AppColors.primary
                                      : d.status == 'rejected'
                                          ? AppColors.red
                                          : AppColors.textMuted,
                                  bg: d.status == 'accepted'
                                      ? AppColors.primaryLight
                                      : d.status == 'rejected'
                                          ? AppColors.redLight
                                          : AppColors.bgPage,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  final InterChannelDraft draft;
  final bool busy;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  const _DraftCard({
    required this.draft,
    required this.busy,
    required this.onAccept,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final other = d.isWholesaleToRetail ? 'Wholesale' : 'Retail';
    final names = d.items.map((i) => i.itemName).where((n) => n.isNotEmpty).join(', ');
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$other #${d.sourceRef.isEmpty ? '—' : d.sourceRef}',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
              StatusPill(
                label: d.isWholesaleToRetail ? 'To purchase' : 'To wholesale sale',
                fg: AppColors.indigo,
                bg: AppColors.indigoLight,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${d.date}${d.sourcePartyName.isNotEmpty ? '  ·  ${d.sourcePartyName}' : ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const Divider(height: 20),
          Text(
            [
              if (names.isNotEmpty) names,
              if (d.totalBirds > 0) '${d.totalBirds} birds',
              '${_kg(d.totalKg)} kg',
            ].join('  ·  '),
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            '${_inr.format(d.amount)}${d.paid > 0 ? '   (paid ${_inr.format(d.paid)})' : ''}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          if (onAccept != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: busy ? null : onAccept,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Review & accept'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: busy ? null : onReject,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Reject'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AcceptResult {
  final String? accountId;
  final String? invoice;
  _AcceptResult({this.accountId, this.invoice});
}

class _AcceptSheet extends StatefulWidget {
  final InterChannelDraft draft;
  const _AcceptSheet({required this.draft});

  @override
  State<_AcceptSheet> createState() => _AcceptSheetState();
}

class _AcceptSheetState extends State<_AcceptSheet> {
  final _invoice = TextEditingController();
  List<Account> _accounts = [];
  String? _accountId;
  bool _loadingAccounts = false;

  @override
  void initState() {
    super.initState();
    if (widget.draft.paid > 0) _loadAccounts();
  }

  @override
  void dispose() {
    _invoice.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    setState(() => _loadingAccounts = true);
    try {
      final list = await AccountService.getAccounts();
      if (mounted) setState(() => _accounts = list);
    } catch (_) {
      // Optional: user can still accept without recording a payment movement.
    } finally {
      if (mounted) setState(() => _loadingAccounts = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final toRetail = d.isWholesaleToRetail;
    return Padding(
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              toRetail ? 'Add to my purchases' : 'Add to my wholesale sales',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bgPage,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Reference: #${d.sourceRef.isEmpty ? '—' : d.sourceRef} · ${d.date}',
                      style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 4),
                  for (final it in d.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        '${it.itemName}${it.size != null ? ' (${it.size})' : ''} — '
                        '${it.noOfBirds} birds · ${_kg(it.kgs)} kg'
                        '${it.rate > 0 ? ' @ ₹${_kg(it.rate)}/kg' : ''}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'Amount ${_inr.format(d.amount)}${d.paid > 0 ? ' · paid ${_inr.format(d.paid)}' : ''}',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            if (toRetail) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _invoice,
                decoration: const InputDecoration(
                  labelText: 'Your invoice number (optional)',
                  hintText: 'Leave blank to auto-generate',
                ),
              ),
            ],
            if (d.paid > 0) ...[
              const SizedBox(height: 14),
              Text(
                toRetail
                    ? 'Paid ${_inr.format(d.paid)} from which account?'
                    : 'Received ${_inr.format(d.paid)} into which account?',
                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              if (_loadingAccounts)
                const LinearProgressIndicator()
              else
                DropdownButtonFormField<String?>(
                  value: _accountId,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text("Don't record a payment movement"),
                    ),
                    for (final a in _accounts)
                      DropdownMenuItem<String?>(
                        value: a.id,
                        child: Text('${a.displayLabel} · ${_inr.format(a.balance)}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 4),
              const Text(
                'Leave blank to record the entry without moving any cash or bank balance.',
                style: TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(
                      context,
                      _AcceptResult(accountId: _accountId, invoice: _invoice.text),
                    ),
                    child: const Text('Accept & save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
    