import '../../utils/table_excel.dart';
import 'package:flutter/material.dart';
import '../../services/api_client.dart';

class CashBankScreen extends StatefulWidget {
  const CashBankScreen({super.key});
  @override
  State<CashBankScreen> createState() => _CashBankScreenState();
}

class _CashBankScreenState extends State<CashBankScreen> {
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  String? _error;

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
    final total = _accounts.fold<num>(0, (s, a) => s + ((a['balance'] as num?) ?? 0));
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
                _Summary('Total balance', _money(total), '${_accounts.length} accounts'),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => open(const _Advances()),
                      icon: const Icon(Icons.savings_outlined),
                      label: const Text('Advances'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => open(const _Parties()),
                      icon: const Icon(Icons.people_outline),
                      label: const Text('Party Tally'),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
                for (final a in _accounts)
                  _Item(
                    title: '${a['name']}',
                    subtitle: _money(a['balance']),
                    icon: '${a['name']}'.toLowerCase().contains('cash')
                        ? Icons.payments_outlined
                        : Icons.account_balance_outlined,
                    onTap: () => open(_History(a)),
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

class _History extends StatelessWidget {
  const _History(this.account);
  final Map<String, dynamic> account;

  // Shop time is IST (UTC+5:30).
  static String _day(Map r) {
    final at = DateTime.tryParse('${r['createdAt']}');
    if (at == null) return '${r['date'] ?? ''}';
    return at.toUtc().add(const Duration(hours: 5, minutes: 30)).toString().substring(0, 10);
  }

  // yyyy-mm-dd -> dd-mm-yyyy (same as the web app).
  static String _show(String iso) {
    final p = iso.split('-');
    return p.length == 3 ? '${p[2]}-${p[1]}-${p[0]}' : iso;
  }

  void _details(BuildContext context, Map r) {
    final credit = (r['credit'] as num?) ?? 0;
    final debit = (r['debit'] as num?) ?? 0;
    final net = credit - debit;
    final bal = r['balance'] as num?;
    final color = net < 0 ? Colors.red.shade700 : Colors.green.shade700;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Forces the sheet to full width whatever the text length.
              const SizedBox(width: double.infinity),
              Text(
                '${net < 0 ? '−' : '+'}${_inr(net.abs())}',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                '${_show(_day(r))}${bal == null ? '' : ' · Balance ${_inr(bal)}'}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              // Selectable so the UTR / reference number can be copied.
              SelectableText('${r['desc'] ?? ''}', style: const TextStyle(fontSize: 14, height: 1.4)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, Map r) {
    final c = Theme.of(context).colorScheme;
    final credit = (r['credit'] as num?) ?? 0;
    final debit = (r['debit'] as num?) ?? 0;
    final net = credit - debit;
    final isIn = net >= 0;
    final bal = r['balance'] as num?;
    final color = isIn ? Colors.green.shade700 : Colors.red.shade700;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _details(context, r),
        child: Container(
          // Same height for every row, one-line or two-line description.
          constraints: const BoxConstraints(minHeight: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withOpacity(0.12),
              child: Icon(isIn ? Icons.south_west : Icons.north_east, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${r['desc'] ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(
                '${isIn ? '+' : '−'}${_inr(net.abs())}',
                style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15),
              ),
              if (bal != null)
                Text(
                  'Bal ${_inr(bal)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: bal < 0 ? Colors.red.shade700 : c.onSurfaceVariant,
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('${account['name']}')),
      body: FutureBuilder(
        future: ApiClient.get('/accounts?accountId=${account['id']}'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as Map)['rows'] as List;
          if (rows.isEmpty) return const Center(child: Text('No transactions yet'));

          num totalIn = 0, totalOut = 0;
          final dayNet = <String, num>{};
          for (final r in rows) {
            final credit = ((r as Map)['credit'] as num?) ?? 0;
            final debit = (r['debit'] as num?) ?? 0;
            totalIn += credit;
            totalOut += debit;
            dayNet[_day(r)] = (dayNet[_day(r)] ?? 0) + credit - debit;
          }

          final children = <Widget>[
            _Summary(
              'Balance',
              _inr((account['balance'] as num?) ?? 0),
              '${rows.length} entries · In ${_inr(totalIn)} · Out ${_inr(totalOut)}',
            ),
          ];
          String? lastDay;
          for (final r in rows) {
            final day = _day(r as Map);
            if (day != lastDay) {
              lastDay = day;
              final net = dayNet[day] ?? 0;
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Row(children: [
                  Text(_show(day),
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
            }
            children.add(_tile(context, r));
          }

          return withExcel(
            // Extra bottom padding so the Excel button never covers the last row.
            ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 88), children: children),
            () {
              String iso(Object? v) {
                final s = '${v ?? ''}';
                return s.length > 10 ? s.substring(0, 10) : s;
              }

              String dmy(String s) => s.split('-').reversed.join('-');
              final dates = [for (final r in rows) iso((r as Map)['date'])]..sort();
              return exportExcel(
                '${account['name']}',
                const ['Date', 'Description', 'Money In', 'Money Out', 'Balance'],
                [for (final r in rows) [dmy(iso(r['date'])), r['desc'], r['credit'] ?? 0, r['debit'] ?? 0, r['balance']]],
                totals: const {2, 3},
                subtitle: 'From: ${dmy(dates.first)}  |  To: ${dmy(dates.last)}  |  ${rows.length} entries',
                from: dates.first,
                to: dates.last,
              );
            },
          );
        },
      ),
    );
  }
}

class _Advances extends StatelessWidget {
  const _Advances();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Party Advances')),
      body: FutureBuilder(
        future: ApiClient.get('/accounts?advances=1'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as Map)['advances'] as List;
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
  const _Parties();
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
              .where((p) => '${p['name']}'.toLowerCase().contains(_q))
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
                        MaterialPageRoute(builder: (_) => _Tally(list[i] as Map))),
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
  const _Tally(this.party);
  final Map party;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${party['name']}')),
      body: FutureBuilder(
        future: ApiClient.get('/accounts?tally=${party['id']}'),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as Map)['rows'] as List;
          if (rows.isEmpty) return const Center(child: Text('No bills or payments'));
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
                    ? '${r['date']}'
                    : '${r['date']} · Pending ${money(r['pending'])}',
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