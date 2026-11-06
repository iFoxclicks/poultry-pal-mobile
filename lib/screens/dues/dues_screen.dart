import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/models.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';

// Read-only view of who owes us / whom we owe, from each party's running
// balance. Shares a reminder message through the system share sheet
// (WhatsApp, SMS, ...) so no extra permissions or packages are needed.
class DuesScreen extends StatefulWidget {
  const DuesScreen({super.key});

  @override
  State<DuesScreen> createState() => _DuesScreenState();
}

class _DuesScreenState extends State<DuesScreen> {
  List<PartyDue> _parties = [];
  bool _loading = true;
  String? _error;
  String _view = 'receivable'; // receivable | payable

  // Search + party-type filter (applied on the device)
  String _query = '';
  String _type = 'all'; // 'all' or an exact party type, e.g. 'Wholesale Customer'

  final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  @override
  void initState() {
    super.initState();
    _load();
  }
Future<void> _load() async {
  setState(() {
    _loading = true;
    _error = null;
  });
  try {
    final results = await Future.wait([
      SalesService.getWholesaleSales(),
      PurchaseService.getPurchases(),
      PartyService.getParties(),
    ]);
    final sales = results[0] as List<WholesaleSaleSummary>;
    final purchases = results[1] as List<PurchaseSummary>;
    final parties = results[2] as List<PartyDue>;

    // Phone / type still come from the party record, matched by name.
    final info = {for (final p in parties) p.name.trim().toLowerCase(): p};

    final toCollect = <String, double>{};
    for (final s in sales.where((s) => s.outstanding > 0.01)) {
      toCollect[s.party] = (toCollect[s.party] ?? 0) + s.outstanding;
    }
    final toPay = <String, double>{};
    for (final p in purchases.where((p) => p.outstanding > 0.01)) {
      toPay[p.supplier] = (toPay[p.supplier] ?? 0) + p.outstanding;
    }

    PartyDue build(String name, double balance) {
      final i = info[name.trim().toLowerCase()];
      return PartyDue(
        id: i?.id ?? name,
        name: name,
        type: i?.type ?? '',
        phone: i?.phone ?? '',
        balance: balance, // + = they owe us, - = we owe them
      );
    }

    final list = [
      for (final e in toCollect.entries) build(e.key, e.value),
      for (final e in toPay.entries) build(e.key, -e.value),
    ];
    if (mounted) setState(() => _parties = list);
  } catch (e) {
    if (mounted) setState(() => _error = 'Could not load party balances');
  } finally {
    if (mounted) setState(() => _loading = false);
  }
}

  Iterable<PartyDue> get _filtered => _parties.where((p) =>
      (_type == 'all' || p.type == _type) && matchesQuery(_query, [p.name, p.phone, p.type]));

  List<PartyDue> get _receivable =>
      (_filtered.where((p) => p.balance > 0.5).toList()..sort((a, b) => b.balance.compareTo(a.balance)));

  List<PartyDue> get _payable =>
      (_filtered.where((p) => p.balance < -0.5).toList()..sort((a, b) => a.balance.compareTo(b.balance)));

  // Distinct party types present in the data (Retail Customer, Wholesale
  // Customer, Supplier...). The filter row only appears when there's a choice.
  List<String> get _types =>
      (_parties.map((p) => p.type).where((t) => t.isNotEmpty).toSet().toList()..sort());

  void _remind(PartyDue p) {
    final amount = _money.format(p.balance.abs());
    Share.share(
      'Hello ${p.name}, this is a reminder that $amount is pending with jagadeesh Poultry. '
      'Kindly clear it at the earliest. Thank you.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final showPayable = _view == 'payable';
    final list = showPayable ? _payable : _receivable;
    final total = list.fold<double>(0, (s, p) => s + p.balance.abs());

    return Scaffold(
      appBar: AppBar(title: const Text('Party Dues')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SearchField(
                  hint: 'Search party name or phone',
                  onChanged: (v) => setState(() => _query = v),
                ),
                if (_types.length > 1) ...[
                  const SizedBox(height: 10),
                  FilterChipRow<String>(
                    value: _type,
                    onChanged: (v) => setState(() => _type = v),
                    options: [
                      const SegmentOption(value: 'all', label: 'All parties'),
                      for (final t in _types) SegmentOption(value: t, label: t),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _buildBody(showPayable, list, total)),
        ],
      ),
    );
  }

  Widget _buildBody(bool showPayable, List<PartyDue> list, double total) {
    return _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? RefreshableList(
                  onRefresh: _load,
                  children: [
                    EmptyState(icon: Icons.cloud_off_rounded, message: _error!, hint: 'Pull down to try again'),
                  ],
                )
              : RefreshableList(
                  onRefresh: _load,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedControl<String>(
                        value: _view,
                        dense: true,
                        options: [
                          SegmentOption(value: 'receivable', label: 'To collect (${_receivable.length})'),
                          SegmentOption(value: 'payable', label: 'To pay (${_payable.length})'),
                        ],
                        onChanged: (v) => setState(() => _view = v),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: showPayable ? AppColors.amberLight : AppColors.greenLight,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            showPayable ? 'Total payable' : 'Total receivable',
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          Text(
                            _money.format(total),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                              color: showPayable ? AppColors.amber : AppColors.green,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (list.isEmpty)
                      (_query.trim().isNotEmpty || _type != 'all')
                          ? const EmptyState(
                              icon: Icons.search_off_rounded,
                              message: 'No parties match your filters',
                              hint: 'Try a different search or party type',
                            )
                          : EmptyState(
                              icon: Icons.check_circle_outline,
                              message: showPayable ? 'Nothing to pay' : 'No pending dues',
                            )
                    else
                      ...list.map((p) => Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(AppRadius.lg),
                              boxShadow: AppShadow.card,
                            ),
                            child: Row(
                              children: [
                                IconChip(
                                  icon: Icons.person_outline,
                                  color: showPayable ? AppColors.amber : AppColors.primary,
                                  size: 36,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                                      Text(
                                        p.phone.isNotEmpty ? '${p.type} · ${p.phone}' : p.type,
                                        style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _money.format(p.balance.abs()),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                    color: showPayable ? AppColors.amber : AppColors.textPrimary,
                                  ),
                                ),
                                if (!showPayable)
                                  IconButton(
                                    tooltip: 'Send reminder',
                                    icon: const Icon(Icons.share_outlined, size: 20, color: AppColors.primary),
                                    onPressed: () => _remind(p),
                                  ),
                              ],
                            ),
                          )),
                  ],
                );
  }
}
