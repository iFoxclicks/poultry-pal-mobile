// ──────────────────────────────────────────────────────────────────
// stock_screen.dart
// ──────────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'stock_movement_screen.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../services/data_services.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';

/// Below this percentage of max an item counts as "low".
const double _kLowPct = 35;

/// Below this (and not low) the bar turns amber.
const double _kMidPct = 70;

class StockScreen extends StatefulWidget {
  const StockScreen({super.key});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  List<StockItem> _stock = [];
  bool _loading = true;
  String? _error;

  // Admin scope: 'all' | 'retail' | 'wholesale' (reloads from the server)
  String _filterType = 'all';

  // Applied on the device, no reload needed.
  String _query = '';
  String _level = 'all'; // 'all' | 'low' | 'ok'

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Which `type` to ask the server for. Admin picks it with the toggle;
  // cashiers/accountants are also restricted server-side.
  String? _typeFilter() {
    final user = context.read<AuthProvider>().user;
    if (user == null) return null;
    if (user.isAdmin) return _filterType == 'all' ? null : _filterType;
    if (user.isCashier) return 'retail';
    if (user.isAccountant) return 'wholesale';
    return null;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stock = await StockService.getStock(type: _typeFilter());
      if (mounted) setState(() => _stock = stock);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is ApiException ? e.message : 'Could not load stock');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isLow(StockItem s) => s.percentage < _kLowPct;

  /// Lowest stock first, so what needs restocking is always on top.
  List<StockItem> get _visible {
    final list = _stock.where((s) {
      if (_level == 'low' && !_isLow(s)) return false;
      if (_level == 'ok' && _isLow(s)) return false;
      return matchesQuery(_query, [s.name, s.size, s.unit, s.type]);
    }).toList();
    list.sort((a, b) {
      final byPct = a.percentage.compareTo(b.percentage);
      if (byPct != 0) return byPct;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  void _setLevel(String v) => setState(() => _level = (_level == v && v != 'all') ? 'all' : v);

  // ── Detail sheet ───────────────────────────────────────────────
  String _qty(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

  void _showDetails(StockItem item) {
    final isWholesale = (item.type?.toLowerCase() ?? '') == 'wholesale';
    final color = _colorFor(item);

    Widget row(String label, String value, {Color? valueColor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
              const Spacer(),
              Text(
                value,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: valueColor ?? AppColors.textPrimary,
                ),
              ),
            ],
          ),
        );

    final hasBirds = (item.birdQty ?? 0) > 0;
    final hasKg = (item.kgQty ?? 0) > 0;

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
              Row(
                children: [
                  IconChip(icon: Icons.inventory_2_outlined, color: color, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                        Text(
                          isWholesale ? 'Wholesale stock' : 'Retail stock',
                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (_isLow(item))
                    const StatusPill(
                      label: 'LOW',
                      fg: AppColors.danger,
                      bg: AppColors.dangerLight,
                      icon: Icons.warning_amber_rounded,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: (item.percentage / 100).clamp(0, 1),
                  color: color,
                  backgroundColor: AppColors.bgPage,
                  minHeight: 8,
                ),
              ),
              const SizedBox(height: 6),
              const Divider(height: 1, color: AppColors.border),
              row('In stock', '${_qty(item.value)} ${item.unit}', valueColor: color),
              const Divider(height: 1, color: AppColors.border),
              row('Max level', '${_qty(item.max)} ${item.unit}'),
              const Divider(height: 1, color: AppColors.border),
              row('Filled', '${item.percentage.toStringAsFixed(0)}%', valueColor: color),
              if (hasBirds) ...[
                const Divider(height: 1, color: AppColors.border),
                row('Birds', _qty(item.birdQty!)),
              ],
              if (hasKg) ...[
                const Divider(height: 1, color: AppColors.border),
                row('Weight', '${item.kgQty!.toStringAsFixed(1)} kg'),
              ],
              if (item.rate != null && item.rate! > 0) ...[
                const Divider(height: 1, color: AppColors.border),
                row(
                  'Rate',
                  '₹${item.rate!.toStringAsFixed(item.rate! % 1 == 0 ? 0 : 2)} / ${item.sellUnit}',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Color _colorFor(StockItem s) => s.percentage < _kLowPct
      ? AppColors.danger
      : (s.percentage < _kMidPct ? AppColors.warning : AppColors.green);

  // ── UI ─────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final isAdmin = user?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Live Inventory'), actions: [
        TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const StockMovementScreen())), child: const Text('Movement')),
      ]),
      body: Column(
        children: [
          // Controls live outside the list so they stay put (and keep their
          // text) while the stock reloads after switching Retail / Wholesale.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isAdmin) ...[
                  SegmentedControl<String>(
                    value: _filterType,
                    dense: true,
                    options: const [
                      SegmentOption(value: 'all', label: 'All'),
                      SegmentOption(value: 'retail', label: 'Retail'),
                      SegmentOption(value: 'wholesale', label: 'Wholesale'),
                    ],
                    onChanged: (val) {
                      if (val == _filterType) return;
                      setState(() => _filterType = val);
                      _load();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                SearchField(
                  hint: 'Search stock items',
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 10),
                _summaryStrip(),
              ],
            ),
          ),
          Expanded(child: _buildBody(isAdmin)),
        ],
      ),
    );
  }

  /// Total / Low / OK counts — tap one to filter the list by it.
  Widget _summaryStrip() {
    final total = _stock.length;
    final low = _stock.where(_isLow).length;
    final ok = total - low;

    return Row(
      children: [
        _StatTile(
          label: 'Total',
          count: total,
          color: AppColors.blue,
          selected: _level == 'all',
          onTap: () => setState(() => _level = 'all'),
        ),
        const SizedBox(width: 8),
        _StatTile(
          label: 'Low',
          count: low,
          color: AppColors.danger,
          icon: Icons.warning_amber_rounded,
          selected: _level == 'low',
          onTap: () => _setLevel('low'),
        ),
        const SizedBox(width: 8),
        _StatTile(
          label: 'OK',
          count: ok,
          color: AppColors.green,
          selected: _level == 'ok',
          onTap: () => _setLevel('ok'),
        ),
      ],
    );
  }

  // Groups a mixed admin stock list into clearly separated Retail /
  // Wholesale sections, so no per-row type badge is needed.
  List<Widget> _buildGroupedByType(List<StockItem> items) {
    final retail = items.where((s) => (s.type?.toLowerCase() ?? 'retail') != 'wholesale').toList();
    final wholesale = items.where((s) => (s.type?.toLowerCase() ?? '') == 'wholesale').toList();

    return [
      if (retail.isNotEmpty) ...[
        _GroupHeader(label: 'Retail Stock', count: retail.length, color: AppColors.blue),
        const SizedBox(height: 8),
        ...retail.map(_row),
        const SizedBox(height: 8),
      ],
      if (wholesale.isNotEmpty) ...[
        _GroupHeader(label: 'Wholesale Stock', count: wholesale.length, color: AppColors.purple),
        const SizedBox(height: 8),
        ...wholesale.map(_row),
      ],
    ];
  }

  Widget _row(StockItem item) => _StockRow(
        item: item,
        color: _colorFor(item),
        isLow: _isLow(item),
        qty: _qty,
        onTap: () => _showDetails(item),
      );

  Widget _buildBody(bool isAdmin) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return RefreshableList(
        onRefresh: _load,
        children: [
          EmptyState(icon: Icons.cloud_off_rounded, message: _error!, hint: 'Pull down to try again'),
        ],
      );
    }

    final items = _visible;
    final filtering = _query.trim().isNotEmpty || _level != 'all';

    return RefreshableList(
      onRefresh: _load,
      children: [
        const SizedBox(height: 4),
        if (items.isEmpty)
          EmptyState(
            icon: filtering ? Icons.search_off_rounded : Icons.inventory_2_outlined,
            message: filtering ? 'No stock items match' : 'No stock items found',
            hint: filtering ? 'Try a different search or filter' : null,
          )
        else if (isAdmin && _filterType == 'all')
          ..._buildGroupedByType(items)
        else
          ...items.map(_row),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Summary tile (Total / Low / OK)
// ──────────────────────────────────────────────────────────────────

class _StatTile extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _StatTile({
    required this.label,
    required this.count,
    required this.color,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? color.withValues(alpha: 0.10) : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: selected ? color : AppColors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 13, color: color),
                      const SizedBox(width: 3),
                    ],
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
                const SizedBox(height: 2),
                Text(
                  '$count',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Group Header — separates Retail vs Wholesale sections for admins
// ──────────────────────────────────────────────────────────────────

class _GroupHeader extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _GroupHeader({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Container(width: 4, height: 16, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 8),
          Text(label.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.9, color: color)),
          const SizedBox(width: 8),
          Text('$count item${count == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Compact stock row
// ──────────────────────────────────────────────────────────────────

class _StockRow extends StatelessWidget {
  final StockItem item;
  final Color color;
  final bool isLow;
  final String Function(double) qty;
  final VoidCallback onTap;

  const _StockRow({
    required this.item,
    required this.color,
    required this.isLow,
    required this.qty,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Live-bird items track both birds and weight; show both like the web stock page.
    final both = (item.birdQty ?? 0) > 0 && (item.kgQty ?? 0) > 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        onTap: onTap,
        child: Column(
          children: [
            Row(
              children: [
                IconChip(icon: Icons.inventory_2_outlined, color: color, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      if (both)
                        Text(
                          '${item.birdQty!.toStringAsFixed(0)} birds · ${item.kgQty!.toStringAsFixed(1)} kg',
                          style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${qty(item.value)} ${item.unit}',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: color),
                    ),
                    if (isLow)
                      const Text(
                        'LOW',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: AppColors.danger,
                        ),
                      )
                    else
                      Text(
                        '${item.percentage.toStringAsFixed(0)}%',
                        style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: (item.percentage / 100).clamp(0, 1),
                color: color,
                backgroundColor: AppColors.bgPage,
                minHeight: 5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}