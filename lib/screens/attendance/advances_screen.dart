import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';

/// Salary advances, read-only (mirrors the web Employees > Advances tab).
class AdvancesScreen extends StatefulWidget {
  const AdvancesScreen({super.key, this.business});

  /// Admin's Retail / Wholesale choice; null for other roles (server-scoped).
  final String? business;

  @override
  State<AdvancesScreen> createState() => _AdvancesScreenState();
}

class _AdvancesScreenState extends State<AdvancesScreen> {
  List<Map<String, dynamic>> _all = [];
  bool _loading = true;
  bool _activeOnly = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.get('/employees/advances');
      final list = [
        for (final a in res['advances'] as List) Map<String, dynamic>.from(a)
      ];
      if (widget.business != null) {
        final staff =
            await EmployeeService.getEmployees(type: widget.business);
        final ids = staff.map((e) => e.id).toSet();
        list.removeWhere((a) => !ids.contains(a['employeeId']));
      }
      if (!mounted) return;
      setState(() {
        _all = list;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException && e.statusCode == 403
            ? 'Your login does not have access to advances.'
            : 'Could not load advances. Pull down to try again.\n$e';
        _loading = false;
      });
    }
  }

  num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
  String _rs(num v) => '₹${v.round()}';
  String _date(dynamic v) {
    final p = '$v'.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : '$v';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = _all.where((a) => a['status'] == 'Active').toList();
    final pending =
        active.fold<num>(0, (s, a) => s + _num(a['balanceRemaining']));
    final people = active.map((a) => a['employeeId']).toSet().length;
    final shown = _activeOnly ? active : _all;

    return Scaffold(
      appBar: AppBar(title: const Text('Advances')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                // lets a short list still be pulled to refresh
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    Text(_error!)
                  else ...[
                    Text('Total pending to recover',
                        style: theme.textTheme.bodyMedium),
                    Text(_rs(pending),
                        style: theme.textTheme.headlineLarge
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    Text('$people employees with pending advance'),
                    const SizedBox(height: 12),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('Pending')),
                        ButtonSegment(value: false, label: Text('All')),
                      ],
                      selected: {_activeOnly},
                      onSelectionChanged: (s) =>
                          setState(() => _activeOnly = s.first),
                    ),
                    const SizedBox(height: 8),
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 32),
                        child: Center(child: Text('No advances to show')),
                      ),
                    for (final a in shown) _tile(a, theme),
                  ],
                ],
              ),
            ),
    );
  }

  Future<void> _repay(Map<String, dynamic> a) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _RepaySheet(advance: a),
    );
    if (saved == true) await _load();
  }

  Widget _tile(Map<String, dynamic> a, ThemeData theme) {
    final amount = _num(a['amount']);
    final balance = _num(a['balanceRemaining']);
    final recovered =
        amount > 0 ? ((amount - balance) / amount).clamp(0, 1).toDouble() : 0.0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                  child: Text('${a['employeeName'] ?? ''}',
                      style: theme.textTheme.titleMedium)),
              Text(_rs(balance), style: theme.textTheme.titleMedium),
            ]),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: recovered),
            const SizedBox(height: 8),
            Text('Given ${_rs(amount)} on ${_date(a['dateGiven'])}'),
            Text('Recover ${'${a['periodType'] ?? ''}'.toLowerCase()}'),
            if ('${a['reason'] ?? ''}'.isNotEmpty) Text('${a['reason']}'),
            if (balance > 0)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: () => _repay(a),
                  child: const Text('Record repayment'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RepaySheet extends StatefulWidget {
  const _RepaySheet({required this.advance});
  final Map<String, dynamic> advance;

  @override
  State<_RepaySheet> createState() => _RepaySheetState();
}

class _RepaySheetState extends State<_RepaySheet> {
  final _amount = TextEditingController();
  List<Account> _accounts = [];
  String _accountId = ''; // '' = do not add to any account
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    AccountService.getAccounts().then((list) {
      if (mounted) setState(() => _accounts = list);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = 'Could not load accounts: $e');
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.trim()) ?? 0;
    final num pending = widget.advance['balanceRemaining'] as num;
    if (amount <= 0 || amount > pending.round()) {
      setState(() => _error = 'Enter an amount from 1 to ${pending.round()}');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ApiClient.post('/employees/advances', {
        'id': widget.advance['id'],
        'amount': amount,
        if (_accountId.isNotEmpty) 'bankAccountId': _accountId,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e\nCheck the pending balance before trying again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Repayment from ${widget.advance['employeeName']}',
              style: Theme.of(context).textTheme.titleMedium),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Amount (₹)'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _accountId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Money goes into'),
            items: [
              const DropdownMenuItem(value: '', child: Text('No account')),
              for (final x in _accounts)
                DropdownMenuItem(value: x.id, child: Text(x.name)),
            ],
            onChanged: (v) => _accountId = v ?? '',
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Record repayment'),
          ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, true),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
