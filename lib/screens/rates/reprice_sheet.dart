import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/wholesale_models.dart';
import '../../services/api_client.dart';
import '../../services/wholesale_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

/// Shown after a day's rate was corrected: lists the bills of that day that used
/// the old rate and re-prices the ticked ones (same as the web "Re-price bills").
/// Only rates / amounts change; stock and payments are untouched and the party
/// balance is re-posted by the server.
Future<void> showRepriceSheet(
  BuildContext context, {
  required String date,
  required List<RateChange> changes,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => _RepriceSheet(date: date, changes: changes),
  );
}

class _RepriceSheet extends StatefulWidget {
  final String date;
  final List<RateChange> changes;
  const _RepriceSheet({required this.date, required this.changes});

  @override
  State<_RepriceSheet> createState() => _RepriceSheetState();
}

class _RepriceSheetState extends State<_RepriceSheet> {
  final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  List<RepriceCandidate> _list = const [];
  final Set<String> _selected = {};
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await WholesaleService.repricePreview(widget.date, widget.changes);
      if (!mounted) return;
      setState(() {
        _list = l;
        _selected
          ..clear()
          ..addAll(l.where((c) => c.autoSelect).map((c) => c.key));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load bills';
        _loading = false;
      });
    }
  }

  double get _totalDiff => _list
      .where((c) => _selected.contains(c.key))
      .fold<double>(0, (s, c) => s + c.diff);

  String _signed(double v) =>
      '${v > 0 ? '+' : v < 0 ? '-' : ''}${_money.format(v.abs())}';

  Future<void> _apply() async {
    if (_selected.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await WholesaleService.repriceApply(
          widget.date, widget.changes, _selected.toList());
      if (!mounted) return;
      final msg = r.failed.isEmpty
          ? 'Updated ${r.updated} bill${r.updated == 1 ? '' : 's'} with the new rate'
          : 'Updated ${r.updated}; ${r.failed.length} failed: ${r.failed.first}';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is ApiException ? e.message : 'Could not re-price')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: h * 0.85),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              16, 0, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Re-price bills?',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                'You changed the rate for ${widget.date}. Bills of that day made with the old rate:',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final c in widget.changes)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${c.stockName}: ${c.oldRate} → ${c.newRate}',
                        style: const TextStyle(fontSize: 11)),
                  ),
              ]),
              const SizedBox(height: 8),
              Flexible(child: _body()),
              const SizedBox(height: 8),
              if (!_loading && _list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Selected change: ${_signed(_totalDiff)}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: Text(_list.isEmpty && !_loading ? 'Close' : 'Skip'),
                  ),
                ),
                if (_list.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _selected.isEmpty || _busy ? null : _apply,
                      child: Text(_busy
                          ? 'Updating…'
                          : 'Update ${_selected.length} bill${_selected.length == 1 ? '' : 's'}'),
                    ),
                  ),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(_error!, style: const TextStyle(color: AppColors.danger)));
    }
    if (_list.isEmpty) {
      return const EmptyState(
        icon: Icons.check_circle_outline_rounded,
        message: 'No bills need re-pricing',
        hint: 'No bill of that day used the old rate',
      );
    }
    return ListView(
      shrinkWrap: true,
      children: [
        for (final c in _list)
          CheckboxListTile(
            value: _selected.contains(c.key),
            onChanged: (v) => setState(() {
              if (v == true) {
                _selected.add(c.key);
              } else {
                _selected.remove(c.key);
              }
            }),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text('${c.party.isEmpty ? '—' : c.party} · ${c.ref}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(
              '${c.kindLabel} · ${c.stockNames} (${c.delta >= 0 ? '+' : ''}${c.delta}/kg)\n'
              '${_money.format(c.oldAmount)} → ${_money.format(c.newAmount)} (${_signed(c.diff)})'
              '${c.note.isEmpty ? '' : '\n${c.note}'}',
              style: const TextStyle(fontSize: 12),
            ),
            isThreeLine: true,
          ),
      ],
    );
  }
}
