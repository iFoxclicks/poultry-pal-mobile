import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/driver_sale_models.dart';
import '../../models/wholesale_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_sale_service.dart';
import '../../services/wholesale_service.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/tare_weights_sheet.dart';

// Forms for the two wholesale pages:
//   WholesaleCashierFormPage     -> retail cashier (Group Master items per customer + slot)
//   WholesaleAccountantFormPage  -> wholesale accountant (bill no + bird type lines)
// Prices follow the web rules; the server re-checks every total on save.

String _money(double v) {
  final hasFraction = (v - v.roundToDouble()).abs() > 0.004;
  return NumberFormat.currency(
          locale: 'en_IN', symbol: '₹', decimalDigits: hasFraction ? 2 : 0)
      .format(v);
}

String _qty(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _disp(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

DateTime? _parseDate(String raw) => DateTime.tryParse(raw) ?? parseAppDate(raw);

double _r2(double v) => (v * 100).roundToDouble() / 100;

String _errText(Object e, String fallback) => e is ApiException ? e.message : fallback;

const _newCustomerKey = '__new__';

Widget _numField(
  TextEditingController c,
  String label, {
  ValueChanged<String>? onChanged,
  bool readOnly = false,
  String? helper,
  String? prefix,
}) =>
    TextField(
      controller: c,
      readOnly: readOnly,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        prefixText: prefix,
        filled: readOnly,
      ),
    );

Widget _section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.toUpperCase(),
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: AppColors.textMuted)),
          const SizedBox(height: 12),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            children[i],
          ],
        ]),
      ),
    );

Widget _dateTile(BuildContext context, String label, DateTime? value,
    ValueChanged<DateTime?> onPicked,
    {bool clearable = false}) {
  return InkWell(
    onTap: () async {
      final now = DateTime.now();
      final d = await showDatePicker(
        context: context,
        initialDate: value ?? now,
        firstDate: DateTime(2020),
        lastDate: DateTime(now.year + 2),
      );
      if (d != null) onPicked(d);
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: clearable && value != null
            ? IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => onPicked(null),
              )
            : const Icon(Icons.calendar_today_rounded, size: 18),
      ),
      child: Text(value == null ? '—' : _disp(value)),
    ),
  );
}

/// Customer dropdown with “+ Add new customer”.
Widget _customerPicker({
  required List<WsCustomer> customers,
  required String value,
  required bool adding,
  required TextEditingController newName,
  required ValueChanged<String> onPicked,
  required VoidCallback onCancelNew,
  String label = 'Customer',
}) {
  if (adding) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: newName,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: 'New $label name'),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(onPressed: onCancelNew, child: const Text('Pick an existing customer')),
      ),
    ]);
  }
  final names = [for (final c in customers) c.name];
  if (value.isNotEmpty && !names.contains(value)) names.insert(0, value);
  return DropdownButtonFormField<String>(
    value: value.isEmpty ? null : value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final n in names) DropdownMenuItem<String>(value: n, child: Text(n)),
      const DropdownMenuItem<String>(
        value: _newCustomerKey,
        child: Text('+ Add new customer', style: TextStyle(color: AppColors.primary)),
      ),
    ],
    onChanged: (v) {
      if (v != null) onPicked(v);
    },
  );
}

/// Paid / method / account / due date.
class _PaymentFields extends StatelessWidget {
  final WholesaleOptions options;
  final TextEditingController paid;
  final String method;
  final ValueChanged<String> onMethod;
  final String? accountId;
  final ValueChanged<String?> onAccount;
  final DateTime? due;
  final ValueChanged<DateTime?> onDue;
  final VoidCallback onChanged;

  const _PaymentFields({
    required this.options,
    required this.paid,
    required this.method,
    required this.onMethod,
    required this.accountId,
    required this.onAccount,
    required this.due,
    required this.onDue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    var accounts = options.accounts
        .where((a) => method == 'cash' ? a.type == 'cash' : a.type != 'cash')
        .toList();
    if (accounts.isEmpty) accounts = options.accounts;
    final valid = accounts.any((a) => a.id == accountId) ? accountId : null;
    return Column(children: [
      _numField(paid, 'Amount received now', prefix: '₹ ', onChanged: (_) => onChanged()),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        value: method,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Payment method'),
        items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')),
          DropdownMenuItem(value: 'bank', child: Text('Bank')),
          DropdownMenuItem(value: 'upi', child: Text('UPI')),
          DropdownMenuItem(value: 'card', child: Text('Card')),
        ],
        onChanged: (v) {
          if (v != null) onMethod(v);
        },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String?>(
        value: valid,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Received in account'),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('—')),
          for (final a in accounts)
            DropdownMenuItem<String?>(value: a.id, child: Text(a.name)),
        ],
        onChanged: onAccount,
      ),
      const SizedBox(height: 12),
      _dateTile(context, 'Due date (optional)', due, onDue, clearable: true),
    ]);
  }
}

Widget _totalRow(String k, String v, {bool bold = false, Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(k, style: const TextStyle(color: AppColors.textMuted))),
        Text(v,
            style: TextStyle(
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                fontSize: bold ? 16 : 14,
                color: color ?? AppColors.textPrimary)),
      ]),
    );

Widget _saveBar({required bool saving, required String label, required VoidCallback onSave}) =>
    SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: Text(saving ? 'Saving…' : label),
          ),
        ),
      ),
    );

// ════════════════════════════════════════════════════════════════════════
// CASHIER
// ════════════════════════════════════════════════════════════════════════
class WholesaleCashierFormPage extends StatefulWidget {
  final String mode;
  final WholesaleOptions options;
  final WholesaleEntry? editing;
  const WholesaleCashierFormPage({
    super.key,
    required this.mode,
    required this.options,
    this.editing,
  });

  @override
  State<WholesaleCashierFormPage> createState() => _WholesaleCashierFormPageState();
}

class _WholesaleCashierFormPageState extends State<WholesaleCashierFormPage> {
  late DateTime _date;
  String _customer = '';
  bool _adding = false;
  final _newName = TextEditingController();
  final _phone = TextEditingController();
  final _adjust = TextEditingController();
  final _paid = TextEditingController();
  String _slot = 'slot1';
  String _method = 'cash';
  String? _accountId;
  DateTime? _due;
  final Map<String, TextEditingController> _qtyCtl = {};
  final Map<String, TextEditingController> _rateCtl = {};
  bool _saving = false;

  WholesaleOptions get _o => widget.options;
  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _date = DateTime.now();
    if (e != null) {
      _date = _parseDate(e.date) ?? DateTime.now();
      _customer = e.party;
      _phone.text = e.phone;
      _adjust.text = e.rateAdjust != 0 ? _qty(e.rateAdjust) : '';
      _paid.text = e.paid > 0 ? _qty(e.paid) : '';
      _slot = e.slot.isEmpty ? 'slot1' : e.slot;
      _method = e.paymentMethod.isEmpty ? 'cash' : e.paymentMethod;
      _accountId = e.accountId.isEmpty ? null : e.accountId;
      _due = e.dueDate.isEmpty ? null : _parseDate(e.dueDate);
      for (final g in e.groupItems) {
        _qtyCtl[g.itemName] = TextEditingController(text: _qty(g.qty));
        _rateCtl[g.itemName] =
            TextEditingController(text: g.rate > 0 ? _qty(g.rate) : '');
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_newName, _phone, _adjust, _paid, ..._qtyCtl.values, ..._rateCtl.values]) {
      c.dispose();
    }
    super.dispose();
  }

  List<WsGroup> get _groups =>
      _o.groups.where((g) => g.party == _customer && g.slot == _slot).toList();

  TextEditingController _q(String k) => _qtyCtl.putIfAbsent(k, () => TextEditingController());
  TextEditingController _r(String k) => _rateCtl.putIfAbsent(k, () => TextEditingController());

  void _clearItems() {
    for (final c in [..._qtyCtl.values, ..._rateCtl.values]) {
      c.clear();
    }
  }

  void _pickCustomer(String v) {
    setState(() {
      if (v == _newCustomerKey) {
        _adding = true;
        _customer = '';
        _adjust.clear();
        _clearItems();
        return;
      }
      _customer = v;
      final c = _o.customerByName(v);
      _phone.text = c?.phone ?? '';
      _adjust.text = (c != null && c.rateAdjustment != 0) ? _qty(c.rateAdjustment) : '';
      _clearItems();
    });
  }

  /// Rate used for an item: typed override, else Rate Master + group rate (+ customer +/-).
  double _computedRate(WsGroup g) {
    final rm = _o.rateForGroup(g, _iso(_date));
    return rm + g.rate + (rm > 0 ? asDouble(_adjust.text) : 0);
  }

  ({double kg, double amount}) _totals() {
    final weightType = _o.customerByName(_customer)?.weightType ?? 'Live';
    var kg = 0.0;
    var amount = 0.0;
    for (final g in _groups) {
      final q = asDouble(_qtyCtl[g.itemName]?.text ?? '');
      if (q <= 0) continue;
      final override = asDouble(_rateCtl[g.itemName]?.text ?? '');
      final rate = override > 0 ? override : _computedRate(g);
      final conv = g.conversionPercent;
      double live;
      if (g.unit == 'piece') {
        if (conv <= 0) continue;
        final meat = q * (conv / 100);
        live = weightType == 'Live' ? meat : meat * conv;
      } else {
        live = weightType == 'Live' ? q : q * conv;
      }
      kg += live;
      amount += live * rate;
    }
    return (kg: kg, amount: amount);
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _save() async {
    final newName = _newName.text.trim();
    if (_adding ? newName.isEmpty : _customer.isEmpty) {
      _snack(_adding ? 'Enter a new customer name' : 'Please select a customer');
      return;
    }
    final items = <Map<String, dynamic>>[];
    for (final g in _groups) {
      final q = asDouble(_qtyCtl[g.itemName]?.text ?? '');
      if (q <= 0) continue;
      if (g.unit == 'piece' && g.conversionPercent <= 0) {
        _snack('"${g.itemName}" is sold by piece but has no Conversion % in Group Master');
        return;
      }
      final rate = asDouble(_rateCtl[g.itemName]?.text ?? '');
      items.add({'itemName': g.itemName, 'qty': q, if (rate > 0) 'rate': rate});
    }
    if (items.isEmpty) {
      _snack('Please enter a quantity for at least one item');
      return;
    }
    final body = <String, dynamic>{
      'date': _iso(_date),
      if (_adding) 'newCustomerName': newName else 'party': _customer,
      'phone': _phone.text.trim(),
      'slot': _slot,
      'items': items,
      'paid': asDouble(_paid.text),
      'paymentMethod': _method,
      if (_accountId != null) 'accountId': _accountId,
      if (_due != null) 'dueDate': _iso(_due!),
      'rateAdjust': asDouble(_adjust.text),
    };
    setState(() => _saving = true);
    try {
      Map<String, dynamic> res;
      if (_isEdit) {
        res = await WholesaleService.update(widget.mode, widget.editing!.id, body);
      } else {
        res = await WholesaleService.create(widget.mode, body);
      }
      if (!mounted) return;
      final warnings = listOf(res, 'warnings');
      _snack(warnings.isNotEmpty
          ? warnings.first.toString()
          : (res['merged'] == true
              ? 'Added to today’s bill for this customer'
              : (_isEdit ? 'Sale updated' : 'Invoice saved')));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(_errText(e, 'Could not save the sale'));
    }
  }

  Widget _itemRow(WsGroup g) {
    final computed = _computedRate(g);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(g.itemName, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
          computed > 0
              ? 'Rate ₹${_qty(_r2(computed))}/kg · ${g.unit == 'piece' ? 'by piece' : 'by kg'}'
              : 'No Rate Master rate — type a rate',
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: _numField(_q(g.itemName), g.unit == 'piece' ? 'Pieces' : 'Qty (kg)',
                onChanged: (_) => setState(() {})),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _numField(_r(g.itemName), 'Rate override', onChanged: (_) => setState(() {})),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals();
    final paid = asDouble(_paid.text);
    final out = (t.amount - paid) > 0 ? t.amount - paid : 0.0;
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit sale' : 'New wholesale sale')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _section('Customer', [
            _dateTile(context, 'Date', _date, (d) => setState(() => _date = d ?? _date)),
            _customerPicker(
              customers: _o.customers,
              value: _customer,
              adding: _adding,
              newName: _newName,
              onPicked: _pickCustomer,
              onCancelNew: () => setState(() => _adding = false),
            ),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            SegmentedControl<String>(
              value: _slot,
              onChanged: (v) => setState(() {
                _slot = v;
                _clearItems();
              }),
              options: const [
                SegmentOption(value: 'slot1', label: 'Slot 1'),
                SegmentOption(value: 'slot2', label: 'Slot 2'),
                SegmentOption(value: 'slot3', label: 'Slot 3'),
              ],
            ),
            _numField(_adjust, 'Rate +/- (₹ per kg)',
                helper: 'Filled from the customer. Added to the Rate Master rate.',
                onChanged: (_) => setState(() {})),
          ]),
          _section('Items', [
            if (_customer.isEmpty)
              const Text('Select a customer to see their items',
                  style: TextStyle(color: AppColors.textMuted))
            else if (groups.isEmpty)
              const Text('No items set up for this customer and slot (Group Master).',
                  style: TextStyle(color: AppColors.textMuted))
            else
              for (final g in groups) _itemRow(g),
          ]),
          _section('Payment', [
            _PaymentFields(
              options: _o,
              paid: _paid,
              method: _method,
              onMethod: (v) => setState(() {
                _method = v;
                _accountId = null;
              }),
              accountId: _accountId,
              onAccount: (v) => setState(() => _accountId = v),
              due: _due,
              onDue: (d) => setState(() => _due = d),
              onChanged: () => setState(() {}),
            ),
          ]),
          AppCard(
            child: Column(children: [
              _totalRow('Total weight', '${_qty(t.kg)} kg'),
              _totalRow('Total amount', _money(t.amount), bold: true),
              _totalRow('Received', _money(paid)),
              _totalRow('Balance', _money(out),
                  bold: true, color: out > 0 ? AppColors.danger : AppColors.success),
            ]),
          ),
        ],
      ),
      bottomNavigationBar: _saveBar(
          saving: _saving, label: _isEdit ? 'Update sale' : 'Save invoice', onSave: _save),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════
// ACCOUNTANT
// ════════════════════════════════════════════════════════════════════════
class WholesaleAccountantFormPage extends StatefulWidget {
  final String mode;
  final WholesaleOptions options;
  final List<WholesaleEntry> history;
  final WholesaleEntry? editing;

  /// A driver's delivery entry being accepted: the form opens pre-filled from it and,
  /// once the bill is saved, the driver entry is marked billed with this bill no.
  final DriverSaleDraft? driverDraft;
  const WholesaleAccountantFormPage({
    super.key,
    required this.mode,
    required this.options,
    required this.history,
    this.editing,
    this.driverDraft,
  });

  @override
  State<WholesaleAccountantFormPage> createState() => _WholesaleAccountantFormPageState();
}

class _WholesaleAccountantFormPageState extends State<WholesaleAccountantFormPage> {
  late DateTime _date;
  final _billNo = TextEditingController();
  final _origBirds = TextEditingController();
  final _origLoad = TextEditingController();
  String _customer = '';
  bool _adding = false;
  final _newName = TextEditingController();
  final _dc = TextEditingController();
  final _remarks = TextEditingController();

  // current bird-type entry
  String _stockId = '';
  final _birds = TextEditingController();
  final _load = TextEditingController();
  final _box = TextEditingController();
  double _noOfBox = 0; // No. of Box from the Weights popup
  final _rate = TextEditingController();
  final _adjust = TextEditingController();
  final List<WsTypeLine> _lines = [];

  final _paid = TextEditingController();
  String _method = 'cash';
  String? _accountId;
  DateTime? _due;
  bool _saving = false;

  WholesaleOptions get _o => widget.options;
  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    _date = DateTime.now();
    final e = widget.editing;
    if (e != null) {
      _date = _parseDate(e.date) ?? DateTime.now();
      _billNo.text = e.billNo;
      _origBirds.text = e.originalBirds > 0 ? _qty(e.originalBirds) : '';
      _origLoad.text = e.originalLoadWeight > 0 ? _qty(e.originalLoadWeight) : '';
      _customer = e.party;
      _dc.text = e.dcNo;
      _remarks.text = e.remarks;
      _adjust.text = e.rateAdjust != 0 ? _qty(e.rateAdjust) : '';
      _paid.text = e.paid > 0 ? _qty(e.paid) : '';
      _method = e.paymentMethod.isEmpty ? 'cash' : e.paymentMethod;
      _accountId = e.accountId.isEmpty ? null : e.accountId;
      _due = e.dueDate.isEmpty ? null : _parseDate(e.dueDate);
      if (e.typeLines.isNotEmpty) {
        _lines.addAll(e.typeLines);
      } else if (e.birds > 0 && e.kg > 0) {
        final sid = asString(e.raw['stockItemId']);
        final st = _o.stockById(sid);
        _lines.add(WsTypeLine(
          stockItemId: sid,
          name: st?.name ?? '',
          size: st?.size ?? '',
          unit: st?.unit ?? '',
          birds: e.birds,
          emptyWeight: e.emptyWeight,
          loadWeight: e.loadWeight,
          netWeight: e.kg,
          rate: e.rate,
          amount: e.amount,
        ));
      }
    } else {
      _billNo.text = _o.latestBillNo;
      _autofillBill();
      final d = widget.driverDraft;
      if (d != null) _loadFromDriver(d);
    }
  }

  WsStock? _findStock(String name, String size) {
    final n = name.trim().toLowerCase();
    final s = size.trim().toLowerCase();
    for (final st in _o.stock) {
      if (st.name.trim().toLowerCase() == n && st.size.trim().toLowerCase() == s) return st;
    }
    // Same as the web Accept: no exact size match -> fall back to the first stock type with
    // that name, so a size typed differently on the driver's phone doesn't drop the row.
    for (final st in _o.stock) {
      if (st.name.trim().toLowerCase() == n) return st;
    }
    return null;
  }

  /// Pre-fills the form from a driver's delivery entry (same rules as the web "Accept").
  void _loadFromDriver(DriverSaleDraft d) {
    _date = _parseDate(d.date) ?? DateTime.now();
    final drvBill = d.billNo.trim();
    // Driver's bill no, unless a saved sale already uses it (then keep the suggested one).
    if (drvBill.isNotEmpty && !widget.history.any((h) => h.billNo.trim() == drvBill)) {
      _billNo.text = drvBill;
    }
    final c = _o.customerByName(d.customerName);
    if (c != null) {
      _customer = c.name;
      _adjust.text = c.rateAdjustment != 0 ? _qty(c.rateAdjustment) : '';
    } else {
      _adding = true;
      _newName.text = d.customerName;
    }
    _dc.text = d.dcNo;
    _remarks.text = [d.notes, if (d.driverName.isNotEmpty) 'Driver: ${d.driverName}']
        .where((x) => x.isNotEmpty)
        .join(' | ');
    if (d.advanceAmount > 0) {
      _paid.text = _qty(d.advanceAmount);
      _method = d.advanceMode.toLowerCase() == 'upi' ? 'upi' : 'cash';
    }

    final adj = asDouble(_adjust.text);
    final isoDate = _iso(_date);
    final needAttention = <String>[];
    var entryFilled = false;
    for (final it in d.items) {
      final st = _findStock(it.itemName, it.size);
      final rm = st == null ? 0.0 : _o.rateForStock(st.id, isoDate);
      final rate = rm > 0 ? _r2(rm + adj) : 0.0;
      if (st != null && it.birds > 0 && it.kg > 0 && rate > 0) {
        _lines.add(WsTypeLine(
          stockItemId: st.id,
          name: st.name,
          size: st.size,
          unit: st.unit,
          birds: it.birds,
          emptyWeight: it.emptyWeight,
          loadWeight: it.loadWeight,
          noOfTare: it.noOfTare,
          netWeight: it.kg,
          rate: rate,
          amount: it.kg * rate,
        ));
      } else if (!entryFilled) {
        // First row that still needs a type / rate opens in the entry fields.
        entryFilled = true;
        _stockId = st?.id ?? '';
        _birds.text = it.birds > 0 ? _qty(it.birds) : '';
        _load.text = it.loadWeight > 0 ? _qty(it.loadWeight) : (it.kg > 0 ? _qty(it.kg) : '');
        _box.text = it.emptyWeight > 0 ? _qty(it.emptyWeight) : '';
        _noOfBox = it.noOfTare;
        _rate.text = rate > 0 ? _qty(rate) : '';
        if (st == null || rate <= 0) needAttention.add(it.itemName);
      } else {
        needAttention.add(it.itemName);
      }
    }
    _autofillBill();
    // The bill autofill may pre-select a Type + Rate in the entry boxes. When the driver's
    // rows are already in the list, leave those boxes empty: a touched entry box makes Save
    // demand another complete line ("Please enter both Birds count and Live Weight").
    if (!entryFilled && _lines.isNotEmpty) {
      _stockId = '';
      _rate.clear();
    }
    // Bill's original birds / load: from the purchase bill or earlier dispatches when found
    // (above); otherwise from the driver's own birds and load weight.
    var seeded = false;
    if (asDouble(_origBirds.text) <= 0) {
      final b = d.items.fold<double>(0, (s, i) => s + i.birds);
      if (b > 0) {
        _origBirds.text = _qty(b);
        seeded = true;
      }
    }
    if (asDouble(_origLoad.text) <= 0) {
      final l = d.items.fold<double>(0, (s, i) => s + (i.loadWeight > 0 ? i.loadWeight : i.kg));
      if (l > 0) {
        _origLoad.text = _qty(_r2(l));
        seeded = true;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _snack(needAttention.isNotEmpty
          ? 'Driver entry loaded — set type / rate for: ${needAttention.join(', ')}'
          : seeded
              ? 'Driver entry loaded — original birds / load taken from the driver; change if the bill is bigger'
              : 'Driver entry loaded — check rate & payment, then save');
    });
  }

  @override
  void dispose() {
    for (final c in [
      _billNo, _origBirds, _origLoad, _newName, _dc, _remarks,
      _birds, _load, _box, _rate, _adjust, _paid,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  List<WholesaleEntry> get _siblings {
    final bill = _billNo.text.trim();
    if (bill.isEmpty) return const [];
    return widget.history
        .where((h) => h.billNo.trim() == bill && h.id != widget.editing?.id)
        .toList();
  }

  /// Fill original birds / load from the purchase bill, else from earlier dispatches of this bill.
  void _autofillBill() {
    final bill = _billNo.text.trim();
    if (bill.isEmpty) return;
    WsPurchaseBill? purchase;
    for (final p in _o.purchaseBills) {
      if (p.billNo.trim() == bill) {
        purchase = p;
        break;
      }
    }
    if (purchase != null) {
      _origBirds.text = purchase.birds > 0 ? _qty(purchase.birds) : '';
      _origLoad.text = purchase.kg > 0 ? _qty(_r2(purchase.kg)) : '';
      if (purchase.stockItemId.isNotEmpty && _stockId.isEmpty) {
        _stockId = purchase.stockItemId;
        _syncRate();
      }
      return;
    }
    final sib = _siblings;
    if (sib.isNotEmpty) {
      final f = sib.first;
      _origBirds.text = f.originalBirds > 0 ? _qty(f.originalBirds) : '';
      _origLoad.text = f.originalLoadWeight > 0 ? _qty(f.originalLoadWeight) : '';
      final sid = asString(f.raw['stockItemId']);
      if (sid.isNotEmpty && _stockId.isEmpty) {
        _stockId = sid;
        _syncRate();
      }
    }
  }

  void _syncRate() {
    final rm = _o.rateForStock(_stockId, _iso(_date));
    if (rm > 0) {
      _rate.text = _qty(_r2(rm + asDouble(_adjust.text)));
    }
  }

  void _pickCustomer(String v) {
    setState(() {
      if (v == _newCustomerKey) {
        _adding = true;
        _customer = '';
        _adjust.clear();
        return;
      }
      _customer = v;
      final c = _o.customerByName(v);
      _adjust.text = (c != null && c.rateAdjustment != 0) ? _qty(c.rateAdjustment) : '';
      _syncRate();
    });
  }

  /// Live weight: Load − Box when typed, else birds × average kg per bird (from stock).
  double? get _live {
    final hasManual = _load.text.trim().isNotEmpty || _box.text.trim().isNotEmpty;
    if (hasManual) {
      final v = asDouble(_load.text) - asDouble(_box.text);
      return v > 0 ? v : 0;
    }
    final birds = asDouble(_birds.text);
    final st = _o.stockById(_stockId);
    if (st == null || birds <= 0) return null;
    var avg = st.averageWeight;
    if (avg <= 0) {
      final bq = st.birdQty ?? st.value;
      final kq = st.kgQty ?? st.value;
      avg = (bq > 0 && kq > 0) ? kq / bq : 0;
    }
    return avg > 0 ? birds * avg : null;
  }

  bool get _entryTouched =>
      _stockId.isNotEmpty ||
      _birds.text.trim().isNotEmpty ||
      _rate.text.trim().isNotEmpty ||
      _load.text.trim().isNotEmpty ||
      _box.text.trim().isNotEmpty;

  /// Builds the line being typed. Returns an error text when it is incomplete.
  (WsTypeLine?, String?) _buildLine() {
    final birds = asDouble(_birds.text);
    final live = _live ?? 0;
    final rate = asDouble(_rate.text);
    if (birds <= 0 || live <= 0) return (null, 'Please enter both Birds count and Live Weight');
    if (rate <= 0) return (null, 'Please enter a valid Rate per kg');
    final st = _o.stockById(_stockId);
    return (
      WsTypeLine(
        stockItemId: _stockId,
        name: st?.name ?? '',
        size: st?.size ?? '',
        unit: st?.unit ?? '',
        birds: birds,
        emptyWeight: asDouble(_box.text),
        loadWeight: asDouble(_load.text),
        noOfTare: _noOfBox,
        netWeight: live,
        rate: rate,
        amount: live * rate,
      ),
      null
    );
  }

  String? _stockError(List<WsTypeLine> lines) {
    final need = <String, List<double>>{};
    for (final l in lines) {
      if (l.stockItemId.isEmpty) continue;
      final n = need.putIfAbsent(l.stockItemId, () => [0, 0]);
      n[0] += l.netWeight;
      n[1] += l.birds;
    }
    for (final entry in need.entries) {
      final st = _o.stockById(entry.key);
      if (st == null) continue;
      if (entry.value[0] > st.availableKg) {
        return 'Not enough stock of ${st.name}! Available: ${_qty(st.availableKg)} kg';
      }
      if (st.birdQty != null && entry.value[1] > st.birdQty!) {
        return 'Not enough birds of ${st.name}! Available: ${_qty(st.birdQty!)} birds';
      }
    }
    return null;
  }

  void _addLine() {
    if (_stockId.isEmpty) {
      _snack('Select a Type first');
      return;
    }
    final (line, err) = _buildLine();
    if (line == null) {
      _snack(err!);
      return;
    }
    final stockErr = _stockError([..._lines, line]);
    if (stockErr != null && !_isEdit) {
      _snack(stockErr);
      return;
    }
    setState(() {
      _lines.add(line);
      _stockId = '';
      _noOfBox = 0;
      for (final c in [_birds, _load, _box, _rate]) {
        c.clear();
      }
    });
  }

  double get _lineBirds => _lines.fold(0.0, (s, l) => s + l.birds);
  double get _lineKg => _lines.fold(0.0, (s, l) => s + l.netWeight);
  double get _lineAmount => _lines.fold(0.0, (s, l) => s + l.amount);

  Future<void> _save() async {
    final newName = _newName.text.trim();
    if (_adding ? newName.isEmpty : _customer.isEmpty) {
      _snack(_adding ? 'Enter a new customer name' : 'Please select a customer');
      return;
    }
    if (_billNo.text.trim().isEmpty) {
      _snack('Please enter a Bill No for this dispatch');
      return;
    }
    final ob = asDouble(_origBirds.text);
    final ol = asDouble(_origLoad.text);
    if (ob <= 0 || ol <= 0) {
      _snack('Please enter the bill’s original Birds and Load Weight');
      return;
    }
    final lines = [..._lines];
    if (lines.isEmpty || _entryTouched) {
      final (line, err) = _buildLine();
      if (line == null) {
        _snack(err!);
        return;
      }
      lines.add(line);
    }
    if (!_isEdit) {
      final se = _stockError(lines);
      if (se != null) {
        _snack(se);
        return;
      }
    }
    final body = <String, dynamic>{
      'date': _iso(_date),
      if (_adding) 'newCustomerName': newName else 'companyName': _customer,
      'dcNo': _dc.text.trim(),
      'billNo': _billNo.text.trim(),
      'originalBirds': ob,
      'originalLoadWeight': ol,
      'typeLines': [for (final l in lines) l.toJson()],
      'totalNoOfTare': lines.fold<double>(0, (t, l) => t + l.noOfTare),
      'paid': asDouble(_paid.text),
      'paymentMethod': _method,
      if (_accountId != null) 'accountId': _accountId,
      if (_due != null) 'dueDate': _iso(_due!),
      'remarks': _remarks.text.trim(),
      'rateAdjust': asDouble(_adjust.text),
    };
    setState(() => _saving = true);
    try {
      Map<String, dynamic> res;
      if (_isEdit) {
        res = await WholesaleService.update(widget.mode, widget.editing!.id, body);
      } else {
        res = await WholesaleService.create(widget.mode, body);
      }
      if (!mounted) return;
      var msg = res['merged'] == true
          ? 'Added to today’s bill for this customer'
          : (_isEdit ? 'Entry updated' : 'Wholesale entry saved');
      final drv = widget.driverDraft;
      if (drv != null && !_isEdit) {
        try {
          await DriverSaleService.markEntered(drv.id, billNo: _billNo.text.trim());
          msg = '$msg · driver entry marked billed';
        } catch (_) {
          msg = 'Sale saved, but the driver entry could not be marked billed';
        }
      }
      if (!mounted) return;
      _snack(msg);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(_errText(e, 'Could not save the entry'));
    }
  }

  /// Weights popup: enter ONE box's load / box weight and the No. of Box — both are
  /// multiplied (same as the web "Box Weight" helper).
  Future<void> _openWeights() async {
    final res = await showTareWeightsSheet(
      context,
      birdsPerBox: true,
      carryBox: asDouble(_box.text),
      carryLoad: asDouble(_load.text),
      carryBirds: asDouble(_birds.text),
      carryNoOfBox: _noOfBox,
    );
    if (res == null || !mounted) return;
    setState(() {
      _load.text = res.load > 0 ? _qty(_r2(res.load)) : '';
      _box.text = res.box > 0 ? _qty(_r2(res.box)) : '';
      _noOfBox = res.noOfBox;
      if (res.birds > 0) _birds.text = _qty(res.birds);
    });
  }

  Widget _typeEntry() {
    final live = _live;
    final rm = _o.rateForStock(_stockId, _iso(_date));
    final adj = asDouble(_adjust.text);
    final amount = (live ?? 0) * asDouble(_rate.text);
    final stockIds = {for (final s in _o.stock) s.id};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      DropdownButtonFormField<String>(
        value: stockIds.contains(_stockId) ? _stockId : null,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Type'),
        items: [
          for (final s in _o.stock)
            DropdownMenuItem<String>(
              value: s.id,
              child: Text('${s.label} · ${s.availability}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() {
          _stockId = v ?? '';
          _syncRate();
        }),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _numField(_birds, 'Birds', onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(child: _numField(_load, 'Load wt (kg)', onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _numField(_box, 'Box weight', onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Live weight (kg)', filled: true),
            child: Text(live == null ? '—' : _qty(_r2(live))),
          ),
        ),
      ]),
      const SizedBox(height: 6),
      TareWeightsButton(
        onPressed: _openWeights,
        load: asDouble(_load.text),
        box: asDouble(_box.text),
        noOfBox: _noOfBox,
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: _numField(_adjust, 'Rate +/-', onChanged: (_) {
            _syncRate();
            setState(() {});
          }),
        ),
        const SizedBox(width: 10),
        Expanded(child: _numField(_rate, 'Rate (₹/kg)', onChanged: (_) => setState(() {}))),
      ]),
      if (_stockId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            rm > 0
                ? 'Rate Master ₹${_qty(rm)} ${adj < 0 ? '−' : '+'} ₹${_qty(adj.abs())} = ₹${_qty(_r2(rm + adj))}'
                : 'No Rate Master rate for this type on/before this date — enter the rate manually.',
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Text('Amount ${_money(amount.roundToDouble())}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        OutlinedButton.icon(
          onPressed: _addLine,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add type'),
        ),
      ]),
    ]);
  }

  Widget _queued() {
    if (_lines.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (var i = 0; i < _lines.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(_lines[i].label, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${_qty(_lines[i].birds)} birds · '
              '${_lines[i].noOfTare > 0 ? '${_qty(_lines[i].noOfTare)} box · ' : ''}'
              '${_qty(_lines[i].netWeight)} kg × ${_qty(_lines[i].rate)}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_money(_lines[i].amount),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
              onPressed: () => setState(() => _lines.removeAt(i)),
            ),
          ]),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    // Totals incl. the line being typed (as the web does)
    WsTypeLine? current;
    if (_entryTouched) {
      final (l, _) = _buildLine();
      current = l;
    }
    final birds = _lineBirds + (current?.birds ?? 0);
    final kg = _lineKg + (current?.netWeight ?? 0);
    final amount = (_lineAmount + (current?.amount ?? 0)).roundToDouble();
    final paid = asDouble(_paid.text);
    final out = amount - paid > 0 ? amount - paid : 0.0;

    final sib = _siblings;
    final sibBirds = sib.fold(0.0, (s, r) => s + r.birds);
    final sibKg = sib.fold(0.0, (s, r) => s + r.netWeight);
    final mortBirds = _isEdit
        ? widget.editing!.mortality
        : sib.fold(0.0, (m, r) => r.mortality > m ? r.mortality : m);
    final mortKg = _isEdit
        ? widget.editing!.mortalityWeight
        : sib.fold(0.0, (m, r) => r.mortalityWeight > m ? r.mortalityWeight : m);
    final ob = asDouble(_origBirds.text);
    final ol = asDouble(_origLoad.text);
    final issuedBirds = sibBirds + birds;
    final issuedKg = sibKg + kg;
    final balBirds = (ob - issuedBirds - mortBirds) > 0 ? ob - issuedBirds - mortBirds : 0.0;
    final balKg = (ol - issuedKg - mortKg) > 0 ? ol - issuedKg - mortKg : 0.0;
    final before = ol > 0 ? ((ol - issuedKg) / ol) * 100 : 0.0;
    final after = ol > 0 ? ((ol - issuedKg - mortKg) / ol) * 100 : 0.0;

    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit entry' : 'New wholesale entry')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _section('Bill', [
            _dateTile(context, 'Date', _date, (d) => setState(() {
                  _date = d ?? _date;
                  _syncRate();
                })),
            Row(children: [
              Expanded(
                child: Focus(
                  onFocusChange: (has) {
                    if (!has) setState(_autofillBill);
                  },
                  child: TextField(
                    controller: _billNo,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Bill No'),
                  ),
                ),
              ),
              if (!_isEdit)
                TextButton(
                  onPressed: () => setState(() {
                    _billNo.text = _o.nextBillNo;
                    _origBirds.clear();
                    _origLoad.clear();
                    _autofillBill();
                  }),
                  child: const Text('New bill'),
                ),
            ]),
            Row(children: [
              Expanded(
                child: _numField(_origBirds, 'Original birds', onChanged: (_) => setState(() {})),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _numField(_origLoad, 'Original load (kg)',
                    onChanged: (_) => setState(() {})),
              ),
            ]),
          ]),
          _section('Customer', [
            _customerPicker(
              customers: _o.customers,
              value: _customer,
              adding: _adding,
              newName: _newName,
              onPicked: _pickCustomer,
              onCancelNew: () => setState(() => _adding = false),
              label: 'Company name',
            ),
            TextField(
              controller: _dc,
              decoration: const InputDecoration(labelText: 'DC No'),
            ),
          ]),
          _section('Bird types', [
            _queued(),
            _typeEntry(),
          ]),
          _section('Payment', [
            _PaymentFields(
              options: _o,
              paid: _paid,
              method: _method,
              onMethod: (v) => setState(() {
                _method = v;
                _accountId = null;
              }),
              accountId: _accountId,
              onAccount: (v) => setState(() => _accountId = v),
              due: _due,
              onDue: (d) => setState(() => _due = d),
              onChanged: () => setState(() {}),
            ),
            TextField(
              controller: _remarks,
              decoration: const InputDecoration(labelText: 'Remarks'),
            ),
          ]),
          AppCard(
            child: Column(children: [
              _totalRow('Birds / live weight', '${_qty(birds)} / ${_qty(_r2(kg))} kg'),
              _totalRow('Total amount', _money(amount), bold: true),
              _totalRow('Received', _money(paid)),
              _totalRow('Balance', _money(out),
                  bold: true, color: out > 0 ? AppColors.danger : AppColors.success),
              const Divider(height: 20),
              _totalRow('Bill balance birds / kg', '${_qty(balBirds)} / ${_qty(_r2(balKg))}'),
              _totalRow('Loss % before / after mortality',
                  '${before.toStringAsFixed(2)} / ${after.toStringAsFixed(2)}'),
            ]),
          ),
        ],
      ),
      bottomNavigationBar: _saveBar(
          saving: _saving, label: _isEdit ? 'Update entry' : 'Save entry', onSave: _save),
    );
  }
}