import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/driver_sale_models.dart';
import '../../models/models.dart' show CustomerOrder, OrderItem;
import '../../models/wholesale_models.dart';
import '../../services/api_client.dart';
import '../../services/driver_sale_service.dart';
import '../../services/wholesale_service.dart';
import '../../services/group_master_service.dart';
import '../../models/group_master_models.dart';
import '../group_master/group_item_sheet.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../widgets/common.dart';
import '../../widgets/search_picker.dart';
import '../../widgets/bill_weighing_sheet.dart';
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
  FocusNode? focusNode,
  ValueChanged<String>? onSubmitted,
}) =>
    TextField(
      controller: c,
      focusNode: focusNode,
      readOnly: readOnly,
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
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
  VoidCallback? onSaveNew,
  String label = 'Customer',
}) {
  if (adding) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: newName,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: 'New $label name'),
      ),
      const SizedBox(height: 10),
      if (onSaveNew != null)
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: onCancelNew,
              child: const Text('Existing customer'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              onPressed: onSaveNew,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Save customer'),
            ),
          ),
        ])
      else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: onCancelNew, child: const Text('Pick an existing customer')),
        ),
    ]);
  }
  final names = [for (final c in customers) c.name];
  if (value.isNotEmpty && !names.contains(value)) names.insert(0, value);
  return SearchPickerField(
    label: label,
    value: value.isEmpty ? null : value,
    options: names,
    addLabel: 'Add new customer',
    addValue: _newCustomerKey,
    onChanged: onPicked,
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
  /// Customer order this invoice is being made for (prefills the form).
  final CustomerOrder? order;
  const WholesaleCashierFormPage({
    super.key,
    required this.mode,
    required this.options,
    this.editing,
    this.order,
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
  final Map<String, FocusNode> _qtyFocus = {};
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String? _pickedItem; // item chosen by code/name search: list shows only this one
  bool _onlyEntered = false; // "Entered" filter: only items with a quantity
  final Set<String> _rateOpen = {}; // items whose rate-override box is open
  bool _saving = false;

  WholesaleOptions? _optOverride; // refreshed after adding a Group Master item
  WholesaleOptions get _o => _optOverride ?? widget.options;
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
    } else if (widget.order != null) {
      _prefillFromOrder(widget.order!);
    }
  }

  /// Fills customer, slot and quantities from the accepted customer order.
  void _prefillFromOrder(CustomerOrder ord) {
    final c = _o.customerByName(ord.customerName);
    if (c == null) {
      _phone.text = ord.customerPhone ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _snack('Select the customer to fill the order items');
      });
      return;
    }
    _customer = c.name;
    _phone.text = c.phone;
    _adjust.text = c.rateAdjustment != 0 ? _qty(c.rateAdjustment) : '';
    bool nameMatches(WsGroup g, dynamic it) {
      final n = g.itemName.trim().toLowerCase();
      final a = (it.itemName ?? '').toString().trim().toLowerCase();
      final b = it.birdType.toString().trim().toLowerCase();
      return n == a || n == b;
    }
    final mine = _o.groups.where((g) => g.party == _customer).toList();
    for (final it in ord.items) {
      for (final g in mine) {
        if (nameMatches(g, it)) {
          _slot = g.slot;
          break;
        }
      }
    }
    for (final it in ord.items) {
      for (final g in mine.where((g) => g.slot == _slot)) {
        if (nameMatches(g, it)) {
          final q = it.kg > 0 ? it.kg : it.birds.toDouble();
          if (q > 0) _q(g.itemName).text = _qty(q);
          break;
        }
      }
    }
  }

  @override
  void dispose() {
    _tick.dispose();
    for (final c in [_newName, _phone, _adjust, _paid, _search, ..._qtyCtl.values, ..._rateCtl.values]) {
      c.dispose();
    }
    for (final n in [_searchFocus, ..._qtyFocus.values]) {
      n.dispose();
    }
    super.dispose();
  }

  List<WsGroup> get _groups =>
      _o.groups.where((g) => g.party == _customer && g.slot == _slot).toList();

  /// Items shown in the list: the item picked by code, else those matching the search text.
  List<WsGroup> get _visibleGroups {
    final all = _groups;
    if (_pickedItem != null) return all.where((g) => g.itemName == _pickedItem).toList();
    final q = _search.text.trim().toLowerCase();
    return all.where((g) {
      if (_onlyEntered && asDouble(_qtyCtl[g.itemName]?.text ?? '') <= 0) return false;
      if (q.isEmpty) return true;
      return g.itemName.toLowerCase().contains(q) || g.itemCode.trim().toLowerCase().contains(q);
    }).toList();
  }

  FocusNode _fn(String k) => _qtyFocus.putIfAbsent(k, () => FocusNode());

  /// Enter on the search box: an exact code (or a single match) is picked and its qty box focused.
  void _onSearchSubmit([String _ = '']) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return;
    final exact = _groups.where((g) => g.itemCode.trim().toLowerCase() == q).toList();
    final matches = _visibleGroups;
    final WsGroup? target =
        exact.isNotEmpty ? exact.first : (matches.length == 1 ? matches.first : null);
    if (target == null) {
      _snack(matches.isEmpty
          ? 'No item with code or name "${_search.text.trim()}" in this slot'
          : 'More than one item matches — type the full code or pick from the list');
      _searchFocus.requestFocus();
      return;
    }
    setState(() => _pickedItem = target.itemName);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fn(target.itemName).requestFocus());
  }

  /// Enter on a quantity box: back to the search box for the next code.
  void _afterQty([String _ = '']) {
    if (_pickedItem == null) {
      FocusScope.of(context).unfocus(); // plain list entry: just close the keyboard
      return;
    }
    setState(() {
      _pickedItem = null;
      _search.clear();
    });
    _searchFocus.requestFocus();
  }

  /// Enter / Next on a quantity box in the plain list: jump to the next item's quantity box.
  void _afterQtyFor(WsGroup g) {
    if (_pickedItem != null) return _afterQty();
    final list = _visibleGroups;
    final i = list.indexWhere((x) => x.itemName == g.itemName);
    if (i >= 0 && i + 1 < list.length) {
      _fn(list[i + 1].itemName).requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
  }

  TextEditingController _q(String k) => _qtyCtl.putIfAbsent(k, () => TextEditingController());
  TextEditingController _r(String k) => _rateCtl.putIfAbsent(k, () => TextEditingController());

  void _clearItems() {
    for (final c in [..._qtyCtl.values, ..._rateCtl.values]) {
      c.clear();
    }
    _search.clear();
    _pickedItem = null;
    _onlyEntered = false;
    _rateOpen.clear();
  }

  /// Web "Add New Customer" Save: create the customer now (so Group Master items can be added
  /// for them), then select them.
  Future<void> _saveNewCustomer() async {
    final name = _newName.text.trim();
    if (name.isEmpty) {
      _snack('Enter a new customer name');
      return;
    }
    final phone = _phone.text;
    try {
      final saved = await WholesaleService.addCustomer(widget.mode, name);
      final res = await WholesaleService.load(mode: widget.mode);
      if (!mounted) return;
      _optOverride = res.options;
      setState(() => _adding = false);
      _newName.clear();
      _pickCustomer(saved);
      if (phone.trim().isNotEmpty) _phone.text = phone;
      _snack('Customer "$saved" added');
    } catch (e) {
      if (mounted) _snack(_errText(e, 'Could not add the customer'));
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

  /// Per-item live kg + amount (shared by the row preview and the totals).
  /// Piece items: meat = pcs * conv/100; kg items: live = qty (Live) or qty*conv.
  ({double kg, double amount, double rate})? _itemCalc(WsGroup g, String weightType) {
    final q = asDouble(_qtyCtl[g.itemName]?.text ?? '');
    if (q <= 0) return null;
    final override = asDouble(_rateCtl[g.itemName]?.text ?? '');
    final rate = override > 0 ? override : _computedRate(g);
    final conv = g.conversionPercent;
    double live;
    if (g.unit == 'piece') {
      if (conv <= 0) return null;
      final meat = q * (conv / 100);
      live = weightType == 'Live' ? meat : meat * conv;
    } else {
      live = weightType == 'Live' ? q : q * conv;
    }
    return (kg: live, amount: live * rate, rate: rate);
  }

  ({double kg, double amount}) _totals() {
    final weightType = _o.customerByName(_customer)?.weightType ?? 'Live';
    var kg = 0.0;
    var amount = 0.0;
    for (final g in _groups) {
      final c = _itemCalc(g, weightType);
      if (c == null) continue;
      kg += c.kg;
      amount += c.amount;
    }
    return (kg: kg, amount: amount);
  }

  double _orderQty(OrderItem it) => it.kg > 0 ? it.kg : it.birds.toDouble();

  /// Order items with no Group Master row for the chosen customer + slot.
  List<OrderItem> get _missingOrderItems {
    final ord = widget.order;
    if (ord == null || _isEdit || _customer.isEmpty) return const [];
    final gs = _groups;
    return ord.items.where((it) {
      final a = (it.itemName ?? '').trim().toLowerCase();
      final b = it.birdType.trim().toLowerCase();
      return !gs.any((g) {
        final n = g.itemName.trim().toLowerCase();
        return n == a || n == b;
      });
    }).toList();
  }

  Widget _missingRow(OrderItem it) {
    final label = (it.itemName ?? '').trim().isNotEmpty ? it.itemName! : it.birdType;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
          child: Text('$label · ${it.qtyText} (not in Group Master)',
              style: const TextStyle(color: AppColors.textMuted)),
        ),
        TextButton(onPressed: () => _addMissingItem(it), child: const Text('Add item')),
      ]),
    );
  }

  Future<void> _addMissingItem(OrderItem it) => _openAddItem(it: it);

  /// Add a Group Master item for the chosen customer + slot (same form as the
  /// web "Add New Item"). When opened from an order line, that line's quantity
  /// is filled in afterwards.
  Future<void> _openAddItem({OrderItem? it}) async {
    if (_customer.isEmpty) {
      _snack('Select a customer first');
      return;
    }
    GroupMasterData? gm;
    try {
      gm = await GroupMasterService.load();
    } catch (_) {}
    if (!mounted) return;
    final fallback = _o.stock.map((s) => s.name).toSet().toList()..sort();
    final types = (gm != null && gm.stockTypes.isNotEmpty) ? gm.stockTypes : fallback;
    String? prefillStock;
    String? prefillName;
    if (it != null) {
      prefillName = (it.itemName ?? '').trim().isNotEmpty ? it.itemName!.trim() : it.birdType;
      for (final t in types) {
        if (t.toLowerCase() == it.birdType.trim().toLowerCase()) prefillStock = t;
      }
    }
    final saved = await showGroupItemSheet(
      context,
      parties: [_customer],
      stockTypes: types,
      cuttingNames: gm?.cuttingNames ?? const [],
      party: _customer,
      lockParty: true,
      slot: _slot,
      lockSlot: true,
      prefillName: prefillName,
      prefillStock: prefillStock,
      suggestedCode: nextItemCode(gm != null
          ? gm.groups.where((g) => g.party == _customer).map((g) => g.itemCode)
          : _o.groups.where((g) => g.party == _customer).map((g) => g.itemCode)),
    );
    if (saved == null || !mounted) return;
    try {
      final res = await WholesaleService.load();
      if (!mounted) return;
      setState(() {
        _optOverride = res.options;
        if (it != null) _q(saved).text = _qty(_orderQty(it));
      });
      _snack('Added "$saved"');
    } catch (e) {
      if (mounted) _snack(_errText(e, 'Item added, but the list could not refresh'));
    }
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
      if (!_isEdit && widget.order != null) 'orderId': widget.order!.id,
    };
    setState(() => _saving = true);
    try {
      Map<String, dynamic> res;
      if (_isEdit) {
        res = await WholesaleService.update(widget.mode, widget.editing!.id, body);
      } else {
        res = await WholesaleService.create(
          widget.mode,
          body,
          summary: '${_adding ? newName : _customer} · ${items.length} item${items.length == 1 ? '' : 's'}',
        );
      }
      if (!mounted) return;
      if (res['queued'] == true) {
        _snack('No internet: saved as a draft. It will be sent automatically.');
        Navigator.pop(context, true);
        return;
      }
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

  /// Compact one-line item: name + rate on the left, quantity box on the right.
  /// The rate override is hidden behind a small ₹ button (opens by itself when the item has
  /// no Rate Master rate, or an override is already typed). Rows with a quantity are tinted.
  Widget _itemRow(WsGroup g) {
    final computed = _computedRate(g);
    final isPiece = g.unit == 'piece';
    final weightType = _o.customerByName(_customer)?.weightType ?? 'Live';
    final calc = _itemCalc(g, weightType);
    final unitWord = isPiece ? 'pc' : 'kg';
    final qtyV = asDouble(_qtyCtl[g.itemName]?.text ?? '');
    final entered = qtyV > 0;
    final hasOverride = (_rateCtl[g.itemName]?.text ?? '').trim().isNotEmpty;
    final showRate = _rateOpen.contains(g.itemName) || hasOverride || computed <= 0;
    final String info;
    if (computed <= 0) {
      info = 'No Rate Master rate — type a rate';
    } else if (isPiece) {
      info = '₹${_qty(_r2(computed))}/kg · by piece'
          '${g.conversionPercent > 0 ? ' · ${_qty(_r2(g.conversionPercent / 100))} kg/pc' : ''}';
    } else {
      info = '₹${_qty(_r2(computed))}/kg';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: entered ? AppColors.successLight : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: entered ? AppColors.success.withOpacity(0.55) : AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.itemCode.isEmpty ? g.itemName : '#${g.itemCode} · ${g.itemName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              Text(info,
                  style: TextStyle(
                      fontSize: 11,
                      color: computed <= 0 ? Colors.red : AppColors.textMuted)),
              if (isPiece && g.conversionPercent <= 0)
                const Text('Set Conversion % for this piece item',
                    style: TextStyle(fontSize: 11, color: Colors.red)),
              if (calc != null)
                Text('${_qty(_r2(calc.kg))} kg · ₹${_qty(_r2(calc.amount))}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
            ]),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: TextField(
              controller: _q(g.itemName),
              focusNode: _fn(g.itemName),
              textAlign: TextAlign.center,
              textInputAction: TextInputAction.next,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              onSubmitted: (_) => _afterQtyFor(g),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: '0',
                suffixText: unitWord,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Rate override',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.currency_rupee_rounded,
                size: 18, color: hasOverride ? AppColors.primary : AppColors.textMuted),
            onPressed: () => setState(() {
              if (_rateOpen.contains(g.itemName)) {
                _rateOpen.remove(g.itemName);
              } else {
                _rateOpen.add(g.itemName);
              }
            }),
          ),
        ]),
        if (showRate)
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 6),
            child: TextField(
              controller: _r(g.itemName),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Rate override (₹/kg)',
                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
            ),
          ),
      ]),
    );
  }

  // Full-screen item entry page listens to this; bumped on every setState of the form.
  final ValueNotifier<int> _tick = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _tick.value++;
  }

  void _onSearchChanged() => setState(() => _pickedItem = null);

  void _clearSearch() => setState(() {
        _search.clear();
        _pickedItem = null;
      });

  /// Opens the full-screen item entry page (search + all items + running total).
  Future<void> _openItemEntry() async {
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ItemEntryPage(host: this),
    ));
    if (!mounted) return;
    setState(() {
      _search.clear();
      _pickedItem = null;
      _onlyEntered = false;
      _rateOpen.clear();
    });
  }

  /// One filled item in the form: name, quantity, amount; tap to edit, ✕ to remove.
  Widget _enteredRow(WsGroup g) {
    final isPiece = g.unit == 'piece';
    final weightType = _o.customerByName(_customer)?.weightType ?? 'Live';
    final calc = _itemCalc(g, weightType);
    final q = asDouble(_qtyCtl[g.itemName]?.text ?? '');
    return InkWell(
      onTap: _openItemEntry,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.itemCode.isEmpty ? g.itemName : '#${g.itemCode} · ${g.itemName}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${_qty(_r2(q))} ${isPiece ? 'pc' : 'kg'}'
                  '${calc != null ? ' · ₹${_qty(_r2(calc.amount))}' : ''}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ]),
          ),
          IconButton(
            tooltip: 'Remove',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => setState(() {
              _q(g.itemName).clear();
              _r(g.itemName).clear();
            }),
          ),
        ]),
      ),
    );
  }

  /// Items with a quantity typed (used by the "Entered" filter and the bottom summary).
  int get _enteredCount =>
      _groups.where((g) => asDouble(_qtyCtl[g.itemName]?.text ?? '') > 0).length;

  Widget _filterChips(int total) {
    final n = _enteredCount;
    return Wrap(spacing: 8, children: [
      ChoiceChip(
        label: Text('All ($total)'),
        selected: !_onlyEntered,
        onSelected: (_) => setState(() => _onlyEntered = false),
      ),
      ChoiceChip(
        label: Text('Entered ($n)'),
        selected: _onlyEntered,
        onSelected: (_) => setState(() => _onlyEntered = true),
      ),
    ]);
  }

  /// Bottom strip: how many items are filled and the running total, always visible.
  Widget _summaryStrip(({double kg, double amount}) t) {
    final n = _enteredCount;
    return Container(
      width: double.infinity,
      color: AppColors.primaryLight,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        Text('$n item${n == 1 ? '' : 's'}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(width: 12),
        Text('${_qty(_r2(t.kg))} kg'),
        const Spacer(),
        Text(_money(t.amount),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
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
              onSaveNew: _saveNewCustomer,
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
            else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.tonalIcon(
                  onPressed: _openItemEntry,
                  icon: const Icon(Icons.edit_note_rounded),
                  label: Text(_enteredCount == 0
                      ? 'Add items (${groups.length} available)'
                      : 'Add / edit items (${groups.length} available)'),
                ),
              ),
              if (_enteredCount == 0)
                const Text('No items added yet',
                    style: TextStyle(color: AppColors.textMuted))
              else
                for (final g in groups)
                  if (asDouble(_qtyCtl[g.itemName]?.text ?? '') > 0) _enteredRow(g),
            ],
            for (final it in _missingOrderItems) _missingRow(it),
            if (_customer.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _openAddItem(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add item'),
                ),
              ),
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
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        _summaryStrip(t),
        _saveBar(saving: _saving, label: _isEdit ? 'Update sale' : 'Save', onSave: _save),
      ]),
    );
  }
}

/// Full-screen item entry for the cashier form: search box, All / Entered filter, one compact
/// line per item, and the running total + Done button at the bottom. It edits the form's own
/// controllers, so nothing is lost when it closes.
class _ItemEntryPage extends StatelessWidget {
  final _WholesaleCashierFormPageState host;
  const _ItemEntryPage({required this.host});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: host._tick,
      builder: (context, _, __) {
        final list = host._visibleGroups;
        return Scaffold(
          appBar: AppBar(
            title: Text(host._customer.isEmpty ? 'Items' : host._customer),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: host._search,
                focusNode: host._searchFocus,
                textInputAction: TextInputAction.go,
                onChanged: (_) => host._onSearchChanged(),
                onSubmitted: host._onSearchSubmit,
                decoration: InputDecoration(
                  labelText: 'Item code or name',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: (host._search.text.isNotEmpty || host._pickedItem != null)
                      ? IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: host._clearSearch,
                        )
                      : null,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: host._filterChips(host._groups.length),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: Text(
                        host._onlyEntered
                            ? 'No quantities entered yet'
                            : 'No item matches that code or name',
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      itemCount: list.length,
                      itemBuilder: (_, i) => host._itemRow(list[i]),
                    ),
            ),
          ]),
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
            host._summaryStrip(host._totals()),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'),
                  ),
                ),
              ),
            ),
          ]),
        );
      },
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
    this.billNo,
    this.billDate,
  });

  /// Set by "Add sale" on a bill card, so the form opens on that bill.
  final String? billNo;
  final String? billDate;

  @override
  State<WholesaleAccountantFormPage> createState() => _WholesaleAccountantFormPageState();
}

class _WholesaleAccountantFormPageState extends State<WholesaleAccountantFormPage> {
  late DateTime _date;
  final _billNo = TextEditingController(); // all bills, joined by ","
  final _addBill = TextEditingController(); // the one being typed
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
  Map<String, dynamic>? _weighings; // bill-style rows, so the sheet reopens as typed
  String _weighSig = ''; // load|box|boxes|birds the rows added up to
  final _rate = TextEditingController();
  final _adjust = TextEditingController();
  final List<WsTypeLine> _lines = [];

  final _paid = TextEditingController();
  String _method = 'cash';
  String? _accountId;
  DateTime? _due;
  bool _saving = false;

  WholesaleOptions? _optOverride; // refreshed after adding a stock item
  WholesaleOptions get _o => _optOverride ?? widget.options;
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
      _billNo.text = widget.billNo ?? _o.latestBillNo;
      if (widget.billDate != null) _date = _parseDate(widget.billDate!) ?? _date;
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
      final lineAdj = c != null ? c.adjustmentFor(st?.size) : adj;
      final rate = rm > 0 ? _r2(rm + lineAdj) : 0.0;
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
          amount: (it.kg * rate).roundToDouble(),
        ));
      } else if (!entryFilled) {
        // First row that still needs a type / rate opens in the entry fields.
        entryFilled = true;
        _stockId = st?.id ?? '';
        _fillAdjust();
        _birds.text = it.birds > 0 ? _qty(it.birds) : '';
        _load.text = it.loadWeight > 0 ? _qty(it.loadWeight) : (it.kg > 0 ? _qty(it.kg) : '');
        _box.text = it.emptyWeight > 0 ? _qty(it.emptyWeight) : '';
        _noOfBox = it.noOfTare;
        _rate.text = rm > 0 ? _qty(rm) : ''; // base rate; Rate +/- is added on top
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
      _billNo, _addBill, _origBirds, _origLoad, _newName, _dc, _remarks,
      _birds, _load, _box, _rate, _adjust, _paid,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  List<WholesaleEntry> get _siblings {
    final bill = _billParts.join(',');
    if (bill.isEmpty) return const [];
    return widget.history
        .where((h) => _splitBills(h.billNo).join(',') == bill && h.id != widget.editing?.id)
        .toList();
  }

  /// A new bill is billed per stock item (size): Original birds / load follow the selected
  /// stock (same as the web). Bills with a purchase or earlier dispatches keep their own.
  void _originalsFromStock() {
    if (_isEdit) return;
    final bill = _billNo.text.trim();
    if (bill.isNotEmpty &&
        (_billPurchases.isNotEmpty ||
            _siblings.isNotEmpty)) {
      return;
    }
    final st = _o.stockById(_stockId);
    if (st == null) return;
    final birds = st.birdQty ?? st.value;
    final kg = st.kgQty ?? st.value;
    _origBirds.text = birds > 0 ? _qty(birds) : '';
    _origLoad.text = kg > 0 ? _qty(_r2(kg)) : '';
  }

  /// A merged bill is typed / stored as "10375,10377".
  static List<String> _splitBills(String text) =>
      text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();

  List<String> get _billParts => _splitBills(_billNo.text);

  /// The only place the bill list changes by hand, so saved birds / load are never
  /// overwritten just because a field lost focus.
  void _setBills(Iterable<String> bills) {
    final hadData = _billPurchases.isNotEmpty || _siblings.isNotEmpty;
    _billNo.text = bills.toSet().join(',');
    if (hadData) {
      _origBirds.clear();
      _origLoad.clear();
    }
    _autofillBill();
  }

  void _commitBill() {
    final typed = _splitBills(_addBill.text);
    _addBill.clear();
    if (typed.isNotEmpty) setState(() => _setBills([..._billParts, ...typed]));
  }

  List<WsPurchaseBill> get _billPurchases => _o.purchaseBills
      .where((p) => _billParts.contains(p.billNo.trim()))
      .toList();

  /// Tick one or more purchase bills that have no wholesale entry yet.
  Future<void> _pickBills() async {
    // Web rule: the entry date's bills (sold ones too), plus those already on this entry.
    final day =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    final bills = _o.purchaseBills
        .where((p) => p.date.startsWith(day) || _billParts.contains(p.billNo))
        .toList();
    final selected = _billParts.toSet();
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Purchase bills · $day',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            Flexible(
              child: bills.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No purchase bills on this date'))
                  : ListView(shrinkWrap: true, children: [
                      for (final p in bills)
                        CheckboxListTile(
                          value: selected.contains(p.billNo),
                          title: Text('Bill ${p.billNo}'),
                          secondary: p.entered
                              ? const Text('Already sold',
                                  style: TextStyle(fontSize: 11, color: AppColors.textMuted))
                              : null,
                          subtitle: Text([
                            '${p.vendor} · ${p.date}',
                            '${_qty(p.birds)} birds · ${_qty(_r2(p.kg))} kg',
                            for (final z in p.sizes)
                              '${z.size}: ${_qty(z.birds)} birds · ${_qty(_r2(z.kg))} kg',
                          ].join('\n')),
                          onChanged: (v) => setSheet(() => v == true
                              ? selected.add(p.billNo)
                              : selected.remove(p.billNo)),
                        ),
                    ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Done'),
              ),
            ),
          ]),
        ),
      ),
    );
    if (done != true || !mounted) return;
    // Nothing changed: keep the birds / load already typed or saved.
    if (selected.length == _billParts.length && selected.containsAll(_billParts)) return;
    setState(() => _setBills(selected));
  }

  /// Fill original birds / load from the purchase bill, else from earlier dispatches of this bill.
  void _autofillBill() {
    final bill = _billNo.text.trim();
    if (bill.isEmpty) return;
    final picked = _billPurchases;
    if (picked.isNotEmpty) {
      final birds = picked.fold<double>(0, (t, p) => t + p.birds);
      final kg = picked.fold<double>(0, (t, p) => t + p.kg);
      _origBirds.text = birds > 0 ? _qty(birds) : '';
      _origLoad.text = kg > 0 ? _qty(_r2(kg)) : '';
      final stockIds = picked.map((p) => p.stockItemId).toSet();
      if (stockIds.length == 1 && stockIds.first.isNotEmpty && _stockId.isEmpty) {
        _stockId = stockIds.first;
      }
      _syncRate();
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

  /// Web "Add New Stock": create a wholesale stock item (name, unit, opening birds / kg)
  /// without leaving the bill, then pick it in the Type dropdown.
  Future<void> _addNewStock() async {
    final name = TextEditingController();
    final birds = TextEditingController();
    final kg = TextEditingController();
    var unit = 'kg';
    String? error;
    var busy = false;
    final newId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Create wholesale stock',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                TextField(
                  controller: name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Stock name *',
                    hintText: 'e.g. Broiler Chicken, Live Birds',
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Unit', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                SegmentedControl<String>(
                  value: unit,
                  onChanged: (v) => setSheet(() => unit = v),
                  options: const [
                    SegmentOption(value: 'kg', label: 'Kg'),
                    SegmentOption(value: 'birds', label: 'Birds'),
                    SegmentOption(value: 'pcs', label: 'Pieces'),
                  ],
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _numField(birds, 'No. of birds')),
                  const SizedBox(width: 10),
                  Expanded(child: _numField(kg, 'Total kg')),
                ]),
                const SizedBox(height: 6),
                const Text(
                  'Usually created automatically when you purchase birds. Enter the opening quantity only when adding manually.',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
                  ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () async {
                              if (name.text.trim().isEmpty) {
                                setSheet(() => error = 'Please enter a stock name');
                                return;
                              }
                              setSheet(() {
                                busy = true;
                                error = null;
                              });
                              try {
                                final id = await WholesaleService.addStock(
                                  name: name.text.trim(),
                                  unit: unit,
                                  birds: asDouble(birds.text),
                                  kg: asDouble(kg.text),
                                );
                                if (ctx.mounted) Navigator.pop(ctx, id);
                              } catch (e) {
                                setSheet(() {
                                  busy = false;
                                  error = _errText(e, 'Could not create the stock');
                                });
                              }
                            },
                      child: Text(busy ? 'Creating...' : 'Create stock'),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    final created = name.text.trim();
    name.dispose();
    birds.dispose();
    kg.dispose();
    if (newId == null || !mounted) return;
    try {
      final res = await WholesaleService.load(mode: widget.mode);
      if (!mounted) return;
      setState(() {
        _optOverride = res.options;
        if (newId.isNotEmpty) _stockId = newId;
        _fillAdjust();
        _syncRate();
      });
      _snack('Stock "$created" ready');
    } catch (e) {
      if (mounted) _snack(_errText(e, 'Stock created, but the list could not refresh'));
    }
  }

  /// Refill Rate +/- for the chosen customer and the selected type's size.
  void _fillAdjust() {
    final c = _o.customerByName(_customer);
    if (c == null) return;
    final a = c.adjustmentFor(_o.stockById(_stockId)?.size);
    _adjust.text = a != 0 ? _qty(a) : '';
  }

  /// Paper Rate of the picked purchase bill(s) for the selected stock; 0 if unclear.
  double get _paperRate {
    var lines = _billPurchases.expand((p) => p.rates).toList();
    final st = _o.stockById(_stockId);
    if (st != null) {
      String n(String s) => s.trim().toLowerCase();
      final same = lines
          .where((l) =>
              n(l.name) == n(st.name) &&
              (l.size.isEmpty || n(l.size) == n(st.size)))
          .toList();
      if (same.isNotEmpty) lines = same;
    }
    final distinct = lines.map((l) => l.paper).toSet();
    if (distinct.length == 1) return distinct.first;
    if (distinct.isEmpty || st == null) return 0;
    final kg = lines.fold<double>(0, (t, l) => t + l.kg);
    return kg > 0
        ? _r2(lines.fold<double>(0, (t, l) => t + l.paper * l.kg) / kg)
        : 0;
  }

  void _syncRate() {
    // The purchase's Paper Rate wins over the Rate Master.
    final paper = _isEdit ? 0.0 : _paperRate;
    if (paper > 0) {
      // Rate +/- applies on top of the Paper Rate too (same as the web).
      _rate.text = _qty(paper);
      return;
    }
    final rm = _o.rateForStock(_stockId, _iso(_date));
    if (rm > 0) {
      _rate.text = _qty(rm);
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
      _adjust.clear();
      if (c != null) _fillAdjust();
      // On edit, keep the entered base rate; only the Rate +/- follows the customer.
      if (!_isEdit) _syncRate();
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

  /// The Rate box holds the base rate (as on the web); this is what gets billed.
  double get _finalRate {
    final base = asDouble(_rate.text);
    return base > 0 ? _r2(base + asDouble(_adjust.text)) : 0;
  }

  /// Builds the line being typed. Returns an error text when it is incomplete.
  (WsTypeLine?, String?) _buildLine() {
    final birds = asDouble(_birds.text);
    final live = _live ?? 0;
    final rate = _finalRate;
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
        amount: (live * rate).roundToDouble(),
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
      if (!st.trackedInBirds && entry.value[0] > st.availableKg) {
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
      _weighings = null;
      _weighSig = '';
      for (final c in [_birds, _load, _box, _rate]) {
        c.clear();
      }
    });
  }

  double get _lineBirds => _lines.fold(0.0, (s, l) => s + l.birds);
  double get _lineKg => _lines.fold(0.0, (s, l) => s + l.netWeight);
  double get _lineAmount => _lines.fold(0.0, (s, l) => s + l.amount);

  Future<void> _save() async {
    _commitBill(); // a number typed but not yet added still counts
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
        res = await WholesaleService.create(
          widget.mode,
          body,
          summary: _adding ? newName : _customer,
          // Marking a driver's entry as billed needs the server straight after.
          allowDraft: widget.driverDraft == null,
        );
      }
      if (!mounted) return;
      if (res['queued'] == true) {
        _snack('No internet: saved as a draft. It will be sent automatically.');
        Navigator.pop(context, true);
        return;
      }
      var msg = res['merged'] == true
          ? 'Added to today’s bill for this customer'
          : (_isEdit ? 'Entry updated' : 'Wholesale entry saved');
      final drv = widget.driverDraft;
      if (drv != null && !_isEdit) {
        try {
          final warning =
              await DriverSaleService.markEntered(drv.id, billNo: _billNo.text.trim());
          msg = '$msg · driver entry marked billed';
          if (warning != null) msg = '$msg · $warning';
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

  String _sigNow() =>
      '${_qty(_r2(asDouble(_load.text)))}|${_qty(_r2(asDouble(_box.text)))}|${_qty(_noOfBox)}|${_qty(asDouble(_birds.text))}';

  /// Bill-style weighing sheet (Box | Load Wt rows, like the paper bill — same as the web).
  /// Rows are reopened as typed unless Load / Box / Birds were edited by hand since.
  Future<void> _openWeights() async {
    final same = _weighings != null && _weighSig == _sigNow();
    final res = await showBillWeighingSheet(
      context,
      carryBox: asDouble(_box.text),
      carryLoad: asDouble(_load.text),
      carryBirds: asDouble(_birds.text),
      carryNoOfBox: _noOfBox,
      initialWeighings: same ? _weighings : null,
    );
    if (res == null || !mounted) return;
    setState(() {
      _load.text = res.load > 0 ? _qty(_r2(res.load)) : '';
      _box.text = res.box > 0 ? _qty(_r2(res.box)) : '';
      _noOfBox = res.noOfBox;
      if (res.birds > 0) _birds.text = _qty(res.birds);
      _weighings = res.weighings;
      _weighSig = _sigNow();
    });
  }

  /// Tap-to-open summary of the bill weighing (Box | Load rows) with the live totals.
  Widget _weighCard(double? live) {
    final load = asDouble(_load.text);
    final box = asDouble(_box.text);
    final has = load > 0 || box > 0 || _noOfBox > 0;
    Widget stat(String k, String v, {Color? c}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(v,
                style: TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w800, color: c ?? AppColors.textPrimary)),
          ]),
        );
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _openWeights,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: has ? AppColors.primaryLight.withOpacity(0.6) : AppColors.bgPage,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: has ? AppColors.primaryIcon : AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.scale_rounded, size: 18, color: AppColors.indigo),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Weighing (bill)',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            ),
            Text(has ? 'Edit' : 'Open',
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
            const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.primary),
          ]),
          if (has) ...[
            const SizedBox(height: 10),
            Row(children: [
              stat('Load', _qty(_r2(load))),
              stat('Empty', _qty(_r2(box))),
              stat('Live', live == null ? '—' : _qty(_r2(live)), c: AppColors.indigo),
              stat('Boxes', _noOfBox > 0 ? _qty(_noOfBox) : '—'),
            ]),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Enter each weighing as Box | Load Wt, like the paper bill.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
            ),
        ]),
      ),
    );
  }

  Widget _typeEntry() {
    final live = _live;
    final rm = _o.rateForStock(_stockId, _iso(_date));
    final adj = asDouble(_adjust.text);
    final amount = (live ?? 0) * _finalRate;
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
          _fillAdjust();
          _syncRate();
          _originalsFromStock();
        }),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _addNewStock,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add new stock'),
        ),
      ),
      const SizedBox(height: 4),
      _weighCard(live),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _numField(_birds, 'Birds', onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(child: _numField(_load, 'Load wt (kg)', onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _numField(_box, 'Empty box wt (kg)', onChanged: (_) => setState(() {}))),
        const SizedBox(width: 10),
        Expanded(
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Live weight (kg)', filled: true),
            child: Text(live == null ? '—' : _qty(_r2(live)),
                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.indigo)),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: _numField(_adjust, 'Rate +/-', onChanged: (_) => setState(() {})),
        ),
        const SizedBox(width: 10),
        Expanded(child: _numField(_rate, 'Rate (₹/kg)', onChanged: (_) => setState(() {}))),
      ]),
      if (_stockId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            _finalRate > 0
                ? 'Billed rate: ₹${_qty(asDouble(_rate.text))} ${adj < 0 ? '−' : '+'} ₹${_qty(adj.abs())} = ₹${_qty(_finalRate)}'
                : rm > 0
                    ? 'Enter the base rate. Rate +/- is added to it.'
                    : 'No Rate Master rate for this type on/before this date — enter the base rate manually.',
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
            if (_billParts.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final bill in _billParts)
                    InputChip(
                      label: Text('Bill $bill'),
                      onDeleted: () => setState(
                          () => _setBills(_billParts.where((x) => x != bill))),
                    ),
                ]),
              ),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _addBill,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _commitBill(),
                  onTapOutside: (_) {
                    _commitBill();
                    FocusManager.instance.primaryFocus?.unfocus();
                  },
                  decoration: InputDecoration(
                    labelText: 'Add bill no',
                    prefixIcon: IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      tooltip: 'Add this bill',
                      onPressed: _commitBill,
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.checklist),
                      tooltip: 'Pick purchase bills',
                      onPressed: _pickBills,
                    ),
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