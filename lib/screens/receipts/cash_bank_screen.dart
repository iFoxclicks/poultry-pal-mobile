import '../../utils/table_excel.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/auth_provider.dart';
import '../../services/api_client.dart';

String _sideLabel(Object? role) => role == 'retail_cashier'
    ? 'Retail'
    : role == 'wholesale_accountant'
        ? 'Wholesale'
        : 'Admin';

class CashBankScreen extends StatefulWidget {
  const CashBankScreen({super.key});
  @override
  State<CashBankScreen> createState() => _CashBankScreenState();
}

class _CashBankScreenState extends State<CashBankScreen> {
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  String? _error;
  String _side = 'all'; // admin only: all | retail_cashier | wholesale_accountant

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.get('/accounts');
      _accounts = (res['accounts'] as List)
          .map((e) => Map<String, dynamic>.from(e))
          .where((a) => a['archived'] != true)
          .toList();
      _error = null;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  String _money(Object? v) => '₹${((v as num?) ?? 0).toStringAsFixed(2)}';

  Future<void> _move(Map<String, dynamic> a, String mode) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    final others = _accounts.where((x) => x['id'] != a['id']).toList();
    String? toId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('${mode == 'add' ? 'Add to' : mode == 'subtract' ? 'Subtract from' : 'Transfer from'} ${a['name']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (mode == 'transfer')
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'To account'),
                  items: [
                    for (final o in others)
                      DropdownMenuItem(value: '${o['id']}', child: Text('${o['name']}'))
                  ],
                  onChanged: (v) => set(() => toId = v),
                ),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount'),
              ),
              TextField(
                controller: note,
                decoration: InputDecoration(labelText: mode == 'transfer' ? 'Note (optional)' : 'Reason'),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await ApiClient.post('/accounts', {
        'id': a['id'],
        'mode': mode,
        'toId': toId,
        'amount': double.tryParse(amount.text.trim()) ?? 0,
        'note': note.text.trim(),
      });
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AuthProvider>().user?.isAdmin ?? false;
    final shown = !isAdmin || _side == 'all'
        ? _accounts
        : _accounts.where((a) => a['role'] == _side).toList();
    final total = shown.fold<num>(0, (s, a) => s + ((a['balance'] as num?) ?? 0));
    void open(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: const Text('Cash & Bank')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (_error != null) Text(_error!),
                if (isAdmin) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All')),
                      ButtonSegment(value: 'retail_cashier', label: Text('Retail')),
                      ButtonSegment(value: 'wholesale_accountant', label: Text('Wholesale')),
                    ],
                    selected: {_side},
                    onSelectionChanged: (s) => setState(() => _side = s.first),
                  ),
                  const SizedBox(height: 12),
                ],
                _Summary('Total balance', _money(total), '${shown.length} accounts'),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => open(_Advances(isAdmin ? _sideKey(_side) : null)),
                      icon: const Icon(Icons.savings_outlined),
                      label: const Text('Advances'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => open(_Parties(isAdmin ? _sideKey(_side) : null)),
                      icon: const Icon(Icons.people_outline),
                      label: const Text('Party Tally'),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                for (final a in shown)
                  _Item(
                    title: '${a['name']}',
                    subtitle: isAdmin
                        ? '${_money(a['balance'])} · ${_sideLabel(a['role'])}'
                        : _money(a['balance']),
                    icon: '${a['name']}'.toLowerCase().contains('cash')
                        ? Icons.payments_outlined
                        : Icons.account_balance_outlined,
                    onTap: () => open(isAdmin ? _HistoryPicker(shown, a) : _History(a)),
                    trailing: PopupMenuButton<String>(
                      onSelected: (m) => _move(a, m),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'add', child: Text('Add')),
                        PopupMenuItem(value: 'subtract', child: Text('Subtract')),
                        PopupMenuItem(value: 'transfer', child: Text('Transfer')),
                      ],
                    ),
                  ),
              ]),
            ),
    );
  }
}

/// 'retail', 'wholesale', or null for All.
String? _sideKey(String side) => side == 'retail_cashier'
    ? 'retail'
    : side == 'wholesale_accountant'
        ? 'wholesale'
        : null;

/// Customers belong to one side; suppliers are shared, so they show on both.
bool _partyOnSide(Object? type, String? side) =>
    side == null ||
    type != (side == 'retail' ? 'Wholesale Customer' : 'Retail Customer');

/// Indian-style money: ₹10,00,000.00 (negative shown with a minus sign).
String _inr(num v) {
  final s = v.abs().toStringAsFixed(2);
  final parts = s.split('.');
  var whole = parts[0];
  if (whole.length > 3) {
    final last3 = whole.substring(whole.length - 3);
    final rest = whole
        .substring(0, whole.length - 3)
        .replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},');
    whole = '$rest,$last3';
  }
  return '${v < 0 ? '−' : ''}₹$whole.${parts[1]}';
}

/// Admin's account transactions with a dropdown to switch between accounts.
class _HistoryPicker extends StatefulWidget {
  const _HistoryPicker(this.accounts, this.initial);
  final List<Map<String, dynamic>> accounts;
  final Map<String, dynamic> initial;

  @override
  State<_HistoryPicker> createState() => _HistoryPickerState();
}

class _HistoryPickerState extends State<_HistoryPicker> {
  late Map<String, dynamic> _account = widget.initial;

  @override
  Widget build(BuildContext context) {
    return _History(
      _account,
      key: ValueKey(_account['id']),
      title: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: '${_account['id']}',
          items: [
            for (final a in widget.accounts)
              DropdownMenuItem(
                value: '${a['id']}',
                child: Text('${a['name']} · ${_sideLabel(a['role'])}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => setState(() => _account =
              widget.accounts.firstWhere((a) => '${a['id']}' == id)),
        ),
      ),
    );
  }
}

num _net(Map r) => ((r['receipt'] as num?) ?? 0) - ((r['payment'] as num?) ?? 0);

double _round2(num n) => (n * 100).round() / 100;

/// A reversal and the entry it cancels add up to zero: hide both (same rule as the web).
List<Map> _withoutReversed(List<Map> rows) {
  final undo = RegExp(r' (reversal|deleted|cancelled)(?= |$)', caseSensitive: false);
  String keyOf(Map r, num amount) => [
        r['accountName'],
        r['role'] ?? '',
        '${r['desc']}'.replaceFirst(undo, ''),
        r['ref'],
        amount.toStringAsFixed(2),
      ].join('|');
  final oldestFirst = [...rows]
    ..sort((a, b) => '${a['createdAt']}'.compareTo('${b['createdAt']}'));
  final open = <String, List<Object?>>{};
  final hidden = <Object?>{};
  final unmatched = <Map>[];
  for (final r in oldestFirst) {
    if (!undo.hasMatch('${r['desc']}')) {
      (open[keyOf(r, _net(r))] ??= []).add(r['id']);
      continue;
    }
    final list = open[keyOf(r, -_net(r))];
    if (list != null && list.isNotEmpty) {
      hidden..add(list.removeLast())..add(r['id']);
    } else {
      unmatched.add(r);
    }
  }
  // Such a reversal is cancelled by the same payment being posted again afterwards.
  for (final r in unmatched) {
    final list = open[keyOf(r, -_net(r))];
    if (list != null && list.isNotEmpty) {
      hidden..add(list.removeAt(0))..add(r['id']);
    }
  }
  return [for (final r in rows) if (!hidden.contains(r['id'])) r];
}

/// A short, readable heading for a row: the party, else the payee inside a UPI narration,
/// else the description. The full text stays in the details sheet.
String _heading(Map r) {
  final party = '${r['party'] ?? ''}'.trim();
  if (party.isNotEmpty) return party;
  final desc = '${r['desc'] ?? ''}'.trim();
  final upi = RegExp(r'UPI\w*\s*/\s*\d+\s*/\s*(?:DR|CR)\s*/\s*([^/]+)', caseSensitive: false)
      .firstMatch(desc);
  final name = upi?.group(1)?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final rest = desc.replaceFirst(RegExp(r'^bank (entry|charge)\s*', caseSensitive: false), '');
  return rest.isEmpty ? desc : rest;
}

class _History extends StatefulWidget {
  const _History(this.account, {super.key, this.title});
  final Map<String, dynamic> account;
  final Widget? title;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  /// First day of the chosen month, or null for all time. Opens on the current month.
  DateTime? _month = _thisMonth();
  bool _showReversed = false;
  late Future<dynamic> _data = _load();

  // Shop time is IST (UTC+5:30).
  static DateTime _thisMonth() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateTime(now.year, now.month);
  }

  static String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<dynamic> _load() => ApiClient.get(
      '/accounts?accountId=${widget.account['id']}&view=web${_month == null ? '' : '&from=${_iso(_month!)}'}');

  void _pick(DateTime? month) => setState(() {
        _month = month;
        _data = _load();
      });

  // yyyy-mm-dd -> dd-mm-yyyy (same as the web app).
  static String _show(String iso) => iso.split('-').reversed.join('-');

  static String _money(num n) => '${n < 0 ? '−' : ''}${_inr(n.abs())}';

  // 2026-10-31 -> "Sat, 31 October"
  static String _dayLabel(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return _show(iso);
    const week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${week[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';
  }

  Widget _monthBar() {
    final m = _month;
    final base = m ?? _thisMonth();
    return Row(children: [
      IconButton(
        tooltip: 'Previous month',
        icon: const Icon(Icons.chevron_left),
        onPressed: () => _pick(DateTime(base.year, base.month - 1)),
      ),
      Expanded(
        child: TextButton.icon(
          icon: const Icon(Icons.calendar_month, size: 18),
          label: Text(m == null ? 'All time' : '${_months[m.month - 1]} ${m.year}'),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: base,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              helpText: 'Pick any day in the month',
            );
            if (picked != null) _pick(DateTime(picked.year, picked.month));
          },
        ),
      ),
      IconButton(
        tooltip: 'Next month',
        icon: const Icon(Icons.chevron_right),
        onPressed: () => _pick(DateTime(base.year, base.month + 1)),
      ),
      TextButton(
        onPressed: () => _pick(m == null ? _thisMonth() : null),
        child: Text(m == null ? 'This month' : 'All'),
      ),
    ]);
  }

  void _details(Map r, num? closing) {
    final net = _net(r);
    final lines = <(String, String)>[
      ('Date', _show('${r['date']}')),
      ('Supplier / Customer', '${r['party'] ?? ''}'),
      ('Type', '${r['kind'] ?? ''}'),
      ('Details', '${r['desc'] ?? ''}'),
      ('Ref', '${r['ref'] ?? ''}'),
      if (closing != null) ('Opening balance', _money(_round2(closing - net))),
      (net < 0 ? 'Money out' : 'Money in', _money(net.abs())),
      if (closing != null) ('Closing balance', _money(closing)),
      ('Note', '${r['note'] ?? ''}'),
      ('By', '${r['createdBy'] ?? ''}'),
    ];
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Forces the sheet to full width whatever the text length.
              const SizedBox(width: double.infinity),
              for (final (label, value) in lines)
                if (value.isNotEmpty) ...[
                  Text(label, style: const TextStyle(fontSize: 11)),
                  // Selectable so the UTR / reference number can be copied.
                  SelectableText(value, style: const TextStyle(fontSize: 14, height: 1.4)),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(Map r, num? closing) {
    final c = Theme.of(context).colorScheme;
    final net = _net(r);
    final isIn = net >= 0;
    final color = isIn ? Colors.green.shade700 : Colors.red.shade700;
    final desc = '${r['desc'] ?? ''}';
    final ref = '${r['ref'] ?? ''}';
    final kind = '${r['kind'] ?? ''}';
    final via = desc.toUpperCase().contains('UPI') ? 'UPI' : kind;
    return InkWell(
      onTap: () => _details(r, closing),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: color.withOpacity(0.12),
            child: Icon(isIn ? Icons.south_west : Icons.north_east, size: 16, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                _heading(r),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(height: 2),
              Text(
                [via, if (ref.isNotEmpty) ref].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.onSurfaceVariant),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '${isIn ? '+' : '−'}${_inr(net.abs())}',
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 14),
            ),
            if (closing != null) ...[
              const SizedBox(height: 2),
              Text(
                'Bal ${_money(closing)}',
                style: TextStyle(
                  fontSize: 11,
                  color: closing < 0 ? Colors.red.shade700 : c.onSurfaceVariant,
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }

  Widget _figure(String label, String value) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70)),
          const SizedBox(height: 2),
          // Shrinks large amounts instead of cutting them off.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white)),
          ),
        ]),
      );

  Widget _totals(String title, num closing, num? opening, num totalIn, num totalOut, int count) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.green.shade800,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(title, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          const Spacer(),
          Text('$count entries', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
        const SizedBox(height: 2),
        Text(_money(closing),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white)),
        const Divider(color: Colors.white24, height: 20),
        Row(children: [
          if (opening != null) ...[_figure('Opening', _money(opening)), const SizedBox(width: 8)],
          _figure('Money in', _inr(totalIn)),
          const SizedBox(width: 8),
          _figure('Money out', _inr(totalOut)),
          const SizedBox(width: 8),
          _figure('Net', _money(_round2(totalIn - totalOut))),
        ]),
      ]),
    );
  }

  Widget _body(Map data) {
    final c = Theme.of(context).colorScheme;
    final current = data['balance'] as num?;
    if (current == null) {
      return const Center(child: Text('Update the web server to see transactions here'));
    }
    // A statement import logs its gap as an adjustment. No money moved, so it is left out.
    final since = <Map>[
      for (final r in data['rows'] as List)
        if (!('${(r as Map)['kind']}' == 'Adjustment' &&
            '${r['note'] ?? ''}'.startsWith('Bank statement closing balance')))
          r
    ];
    final m = _month;
    final to = m == null ? null : _iso(DateTime(m.year, m.month + 1, 0));
    final period = <Map>[
      for (final r in since)
        if (to == null || '${r['date']}'.compareTo(to) <= 0) r
    ];
    final rows = _showReversed ? period : _withoutReversed(period);

    // Balances are worked back from today's balance, so a past month is correct too.
    num sum(Iterable<Map> list) => list.fold<num>(0, (s, r) => s + _net(r));
    final closing = _round2(current - (sum(since) - sum(period)));
    final opening = m == null ? null : _round2(current - sum(since));
    final balances = <Object?, num>{};
    num run = closing;
    for (final r in rows) {
      balances[r['id']] = _round2(run);
      run -= _net(r);
    }

    num totalIn = 0, totalOut = 0;
    final dayNet = <String, num>{};
    for (final r in rows) {
      totalIn += (r['receipt'] as num?) ?? 0;
      totalOut += (r['payment'] as num?) ?? 0;
      dayNet['${r['date']}'] = (dayNet['${r['date']}'] ?? 0) + _net(r);
    }

    final children = <Widget>[
      _totals(m == null ? 'Balance' : 'Closing balance', closing, opening, totalIn, totalOut,
          rows.length),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 0, 0),
        child: Row(children: [
          const Text('Transactions', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const Spacer(),
          TextButton.icon(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            icon: Icon(_showReversed ? Icons.visibility : Icons.visibility_off, size: 16),
            label: Text(_showReversed ? 'Reversed shown' : 'Reversed hidden',
                style: const TextStyle(fontSize: 12)),
            onPressed: () => setState(() => _showReversed = !_showReversed),
          ),
        ]),
      ),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: Text('No transactions in this period')),
        ),
    ];
    final days = <String, List<Map>>{};
    for (final r in rows) {
      (days['${r['date']}'] ??= []).add(r);
    }
    for (final entry in days.entries) {
      final net = dayNet[entry.key] ?? 0;
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Row(children: [
          Text(_dayLabel(entry.key),
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: c.onSurfaceVariant)),
          const Spacer(),
          Text(
            '${net < 0 ? '−' : '+'}${_inr(net.abs())}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: net < 0 ? Colors.red.shade700 : Colors.green.shade700,
            ),
          ),
        ]),
      ));
      children.add(Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (i, r) in entry.value.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 56),
            _tile(r, balances[r['id']]),
          ],
        ]),
      ));
    }

    // Extra bottom padding so the Excel button never covers the last row.
    final list = ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 88), children: children);
    if (rows.isEmpty) return list;
    return withExcel(list, () {
      final from = m == null ? '${rows.last['date']}' : _iso(m);
      final until = to ?? '${rows.first['date']}';
      return exportExcel(
        '${widget.account['name']}',
        const ['Date', 'Supplier / Customer', 'Type', 'Details', 'Ref', 'Opening Balance', 'Money In', 'Money Out', 'Closing Balance'],
        [
          for (final r in rows)
            [
              _show('${r['date']}'),
              r['party'],
              r['kind'],
              r['desc'],
              r['ref'],
              _round2(balances[r['id']]! - _net(r)),
              r['receipt'] ?? 0,
              r['payment'] ?? 0,
              balances[r['id']],
            ]
        ],
        totals: const {6, 7},
        subtitle: 'From: ${_show(from)}  |  To: ${_show(until)}  |  ${rows.length} entries',
        from: from,
        to: until,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: widget.title ?? Text('${widget.account['name']}')),
      body: Column(children: [
        _monthBar(),
        Expanded(
          child: FutureBuilder(
            future: _data,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) return Center(child: Text('${snap.error}'));
              return _body(snap.data as Map);
            },
          ),
        ),
      ]),
    );
  }
}

class _Advances extends StatelessWidget {
  const _Advances(this.side);
  final String? side;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Party Advances')),
      body: FutureBuilder(
        future: ApiClient.get('/accounts?advances=1'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = ((snap.data as Map)['advances'] as List)
              .where((r) => _partyOnSide(r['type'], side))
              .toList();
          if (rows.isEmpty) return const Center(child: Text('No advances'));
          return withExcel(
            ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 88), children: [
            _Summary(
                'Total advances',
                '₹${rows.fold<num>(0, (s, r) => s + (r['advance'] as num)).toStringAsFixed(2)}',
                '${rows.length} parties'),
            const SizedBox(height: 16),
            for (final r in rows)
              _Item(
                title: '${r['name']}',
                subtitle: r['type'] == 'Supplier' ? 'We gave · Supplier' : 'Received · ${r['type']}',
                icon: r['type'] == 'Supplier' ? Icons.north_east : Icons.south_west,
                trailing: Text('₹${(r['advance'] as num).toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ]),
            () => exportExcel('Party Advances', const ['Type','Party','Advance'],
                [for (final r in rows) [r['type'], r['name'], r['advance']]], totals: const {2}),
          );
        },
      ),
    );
  }
}

class _Parties extends StatefulWidget {
  const _Parties(this.side);
  final String? side;
  @override
  State<_Parties> createState() => _PartiesState();
}

class _PartiesState extends State<_Parties> {
  final _future = ApiClient.get('/parties?all=1');
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Party Tally')),
      body: FutureBuilder(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = ((snap.data as Map)['parties'] as List)
              .where((p) =>
                  _partyOnSide(p['type'], widget.side) &&
                  '${p['name']}'.toLowerCase().contains(_q))
              .toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(labelText: 'Search party'),
                onChanged: (v) => setState(() => _q = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: _Item(
                    title: '${list[i]['name']}',
                    subtitle: '${list[i]['type']}',
                    icon: Icons.person_outline,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => _Tally(list[i] as Map, widget.side))),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Tally extends StatelessWidget {
  const _Tally(this.party, this.side);
  final Map party;
  final String? side;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${party['name']}')),
      body: FutureBuilder(
        future: ApiClient.get('/accounts?tally=${party['id']}'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          // Only a supplier is shared, so only their entries are split by side. A customer
          // keeps every bill, whichever stock it came from. Unknown sides show on both.
          final rows = ((snap.data as Map)['rows'] as List)
              .where((r) =>
                  side == null ||
                  party['type'] != 'Supplier' ||
                  r['side'] == null ||
                  r['side'] == side)
              .toList();
          if (rows.isEmpty) return const Center(child: Text('No bills or payments'));
          // Side labels are for the admin's All view only.
          final isAdmin = context.read<AuthProvider>().user?.isAdmin ?? false;
          String label(Object? s) => !isAdmin || side != null || s == null
              ? ''
              : (s == 'retail' ? ' · Retail' : ' · Wholesale');
          String money(Object? v) => '₹${((v as num?) ?? 0).toStringAsFixed(2)}';
          return withExcel(
            ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 88), children: [
            _Summary(
                'Pending on bills',
                money(rows.fold<num>(0, (s, r) => s + ((r['pending'] as num?) ?? 0))),
                '${rows.length} entries'),
            const SizedBox(height: 16),
            for (final r in rows)
              _Item(
                title: '${r['title']}',
                subtitle: r['pending'] == null
                    ? '${r['date']}${label(r['side'])}'
                    : '${r['date']} · Pending ${money(r['pending'])}${label(r['side'])}',
                icon: r['pending'] == null ? Icons.currency_rupee : Icons.receipt_long_outlined,
                trailing: Text(money(r['amount']),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ]),
            () => exportExcel('${party['name']} Tally', const ['Date','Particulars','Bill Amount','Receipt / Payment','Pending'],
                [for (final r in rows) [r['date'], r['title'], r['pending'] == null ? null : r['amount'], r['pending'] == null ? r['amount'] : null, r['pending']]], totals: const {2, 4}),
          );
        },
      ),
    );
  }
}

/// Highlight card at the top of a page.
class _Summary extends StatelessWidget {
  const _Summary(this.label, this.value, this.note);
  final String label, value, note;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: c.primary, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: c.onPrimary)),
        const SizedBox(height: 6),
        FittedBox(
          child: Text(value,
              style: TextStyle(color: c.onPrimary, fontSize: 30, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 4),
        Text(note, style: TextStyle(color: c.onPrimary, fontSize: 12)),
      ]),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.title, required this.subtitle, required this.icon, this.trailing, this.onTap});
  final String title, subtitle;
  final IconData icon;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: c.primaryContainer,
          child: Icon(icon, color: c.onPrimaryContainer),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: trailing,
      ),
    );
  }
}