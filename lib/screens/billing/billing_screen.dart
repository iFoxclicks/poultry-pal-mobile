import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../services/invoice_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final _customerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final List<SaleItem> _cart = [];
  bool _saving = false;
  String? _error;
  String _payment = 'Cash';

  // Retail stock the cashier can pick from. Cart lines carry the stock id, so
  // the server deducts from the exact item (name + size) that was chosen.
  List<StockItem> _stock = [];
  bool _stockLoading = true;

  @override
  void initState() {
    super.initState();
    _loadStock();
  }

  Future<void> _loadStock() async {
    try {
      final items = await StockService.getStock(type: 'retail');
      if (mounted) setState(() => _stock = items);
    } catch (_) {
      // Leave the list empty; the picker shows a retry hint.
    } finally {
      if (mounted) setState(() => _stockLoading = false);
    }
  }

  void _addItemDialog() {
    if (_stock.isEmpty) {
      setState(() => _error = _stockLoading
          ? 'Stock is still loading, try again in a moment'
          : 'No retail stock found. Pull to refresh the Stock tab and retry.');
      _loadStock();
      return;
    }
    StockItem? selected;
    final qtyCtrl = TextEditingController();
    final rateCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const Text('Add Item', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              DropdownButtonFormField<StockItem>(
                value: selected,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Item', prefixIcon: Icon(Icons.egg_outlined)),
                items: _stock
                    .map((s) => DropdownMenuItem(value: s, child: Text(s.displayName, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setSheet(() {
                  selected = v;
                  if (v?.rate != null && v!.rate! > 0) rateCtrl.text = v.rate!.toString();
                }),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Quantity (${selected?.sellUnit ?? 'Kg'})',
                        prefixIcon: const Icon(Icons.scale_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: rateCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Rate/${selected?.sellUnit ?? 'Kg'}',
                        prefixIcon: const Icon(Icons.currency_rupee),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    final qty = double.tryParse(qtyCtrl.text) ?? 0;
                    final rate = double.tryParse(rateCtrl.text) ?? 0;
                    final item = selected;
                    if (item == null || qty <= 0 || rate <= 0) return;
                    setState(() {
                      _error = null;
                      _cart.add(SaleItem(
                        name: item.name,
                        qty: qty,
                        rate: rate,
                        stockId: item.id,
                        unit: item.unit,
                        size: item.size,
                        unitLabel: item.sellUnit,
                      ));
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Add to Cart'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double get _total => _cart.fold(0, (sum, i) => sum + i.total);

  Future<void> _checkout() async {
    if (_cart.isEmpty) {
      setState(() => _error = 'Add at least one item');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final billNo = 'B${DateTime.now().millisecondsSinceEpoch}';
      final customer =
          _customerCtrl.text.trim().isEmpty ? 'Walk-in' : _customerCtrl.text.trim();

      await SalesService.createRetailSale(
        billNo: billNo,
        customer: customer,
        phone: _phoneCtrl.text.trim(),
        paymentMethod: _payment,
        items: _cart,
      );

      final sale = RetailSale(
        id: '',
        date: _todayStr(),
        billNo: billNo,
        customer: customer,
        phone: _phoneCtrl.text.trim(),
        totalKg: _cart.fold(0, (s, i) => s + i.qty),
        amount: _total,
        cashier: '',
        items: _cart,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sale recorded successfully')),
        );
      }

      setState(() {
        _cart.clear();
        _customerCtrl.clear();
        _phoneCtrl.clear();
      });

      // Offer to share the invoice right after checkout.
      if (mounted) {
        try {
          await InvoiceService.shareRetailInvoice(sale);
        } catch (e) {
          // PDF sharing not available on web
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('PDF sharing not available on web')),
            );
          }
        }
      }
    } catch (e) {
      // Show the server's reason (e.g. "Insufficient stock for ...") instead of a generic message.
      setState(() => _error = e is ApiException ? e.message : 'Failed to record sale. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _todayStr() {
    final d = DateTime.now();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Retail Billing')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customerCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Customer (optional)',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone (for WhatsApp invoice)',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedControl<String>(
                    value: _payment,
                    dense: true,
                    options: const [
                      SegmentOption(value: 'Cash', label: 'Cash'),
                      SegmentOption(value: 'UPI', label: 'UPI'),
                      SegmentOption(value: 'Card', label: 'Card'),
                    ],
                    onChanged: (v) => setState(() => _payment = v),
                  ),
                ),
                const SizedBox(height: 18),
                SectionLabel('Cart · ${_cart.length} item${_cart.length == 1 ? '' : 's'}'),
                const SizedBox(height: 8),
                if (_cart.isEmpty)
                  const EmptyState(
                    icon: Icons.shopping_basket_outlined,
                    message: 'No items added yet',
                    hint: 'Tap "Add Item" below to start a bill',
                  )
                else
                  ..._cart.asMap().entries.map((e) {
                    final i = e.key;
                    final item = e.value;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        boxShadow: AppShadow.card,
                      ),
                      child: Row(
                        children: [
                          const IconChip(icon: Icons.egg_outlined, color: AppColors.primary, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (item.size != null && item.size!.isNotEmpty) ? '${item.name} · ${item.size!.toUpperCase()}' : item.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                ),
                                Text(
                                  '${item.qty} ${item.unitLabel} × ₹${item.rate.toStringAsFixed(2)}',
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '₹${item.total.toStringAsFixed(2)}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                            onPressed: () => setState(() => _cart.removeAt(i)),
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _addItemDialog,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Item'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.border)),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, -4))],
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5)),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total', style: TextStyle(fontSize: 14, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                      Text(
                        '₹${_total.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.green),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _checkout,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Icon(Icons.check_circle_outline, size: 20),
                      label: Text(_saving ? 'Saving…' : 'Complete Sale & Share Invoice'),
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.green),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _customerCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }
}
