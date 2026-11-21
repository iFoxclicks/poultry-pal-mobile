import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../models/rate_models.dart';
import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/rate_service.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'rate_calendar_screen.dart';
import 'reprice_sheet.dart';

// Set / edit the day's rate for each item. Same data as the web Rate Master:
// one rate per item per date, priced per kg or per piece.
class RateMasterScreen extends StatefulWidget {
  const RateMasterScreen({super.key});

  @override
  State<RateMasterScreen> createState() => _RateMasterScreenState();
}

class _RateMasterScreenState extends State<RateMasterScreen> {
  static final _iso = DateFormat('yyyy-MM-dd');
  static final _display = DateFormat('dd-MM-yyyy');
  final _money =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  DateTime _date = DateTime.now();
  String _type = 'all'; // admin only: all | retail | wholesale
  RateSheet? _sheet;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _requestId = 0;

  final Map<String, TextEditingController> _ctrl = {};
  final Map<String, String> _unit = {};

  bool get _isAdmin => context.read<AuthProvider>().user?.isAdmin ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _load() async {
    final id = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sheet = await RateService.getSheet(
        _iso.format(_date),
        type: _isAdmin && _type != 'all' ? _type : null,
      );
      if (!mounted || id != _requestId) return;
      _resetControllers(sheet);
      setState(() => _sheet = sheet);
    } on ApiException catch (e) {
      if (mounted && id == _requestId) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && id == _requestId) {
        setState(() => _error = 'Could not load rates');
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _resetControllers(RateSheet sheet) {
    final old = _ctrl.values.toList();
    _ctrl.clear();
    _unit.clear();
    for (final item in sheet.items) {
      final saved = sheet.rates[item.id];
      _ctrl[item.id] =
          TextEditingController(text: saved != null ? _fmt(saved.rate) : '');
      final su = item.stockUnit.toLowerCase();
      _unit[item.id] = saved?.unit ??
          sheet.previous[item.id]?.unit ??
          ((su.startsWith('pc') || su.startsWith('piece')) ? 'piece' : 'kg');
    }
    // Dispose the old controllers only after the old fields have left the tree.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
  }

  double? _parsed(String id) =>
      double.tryParse((_ctrl[id]?.text ?? '').replaceAll(',', '').trim());

  bool _dirty(RateItem item) {
    final v = _parsed(item.id);
    if (v == null || v <= 0) return false;
    final saved = _sheet?.rates[item.id];
    return saved == null ||
        (saved.rate - v).abs() > 0.0001 ||
        saved.unit != _unit[item.id];
  }

  List<RateItem> get _dirtyItems =>
      (_sheet?.items ?? const <RateItem>[]).where(_dirty).toList();

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _save() async {
    final dirty = _dirtyItems;
    if (dirty.isEmpty || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final saved = await RateService.save(_iso.format(_date), [
        for (final i in dirty)
          {'stockId': i.id, 'rate': _parsed(i.id), 'unit': _unit[i.id]},
      ]);
      if (saved.queued) {
        _snack('No internet: rates saved as a draft. They will be sent automatically.');
        return;
      }
      _snack('Saved ${dirty.length} rate${dirty.length == 1 ? '' : 's'}');
      await _load();
      // A rate that replaced an earlier one: bills made with the old rate can be re-priced.
      if (mounted && saved.changes.isNotEmpty) {
        await showRepriceSheet(context, date: saved.date, changes: saved.changes);
      }
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('Could not save rates');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openCalendar() async {
    final picked = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(
        builder: (_) => RateCalendarScreen(
          openDate: _date,
          type: _isAdmin && _type != 'all' ? _type : null,
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
      _load();
    }
  }

  void _shift(int days) {
    setState(() => _date = _date.add(Duration(days: days)));
    _load();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
      _load();
    }
  }

  String _shortDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : DateFormat('dd MMM').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final dirtyCount = _dirtyItems.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rate Master'),
        actions: [
          IconButton(
            tooltip: 'Rate calendar',
            icon: const Icon(Icons.calendar_month_rounded),
            onPressed: _openCalendar,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous day',
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => _shift(-1),
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: _pickDate,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.calendar_today_rounded,
                                  size: 16, color: AppColors.primary),
                              const SizedBox(width: 8),
                              Text(
                                _display.format(_date),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => _shift(1),
                    ),
                  ],
                ),
                if (_isAdmin) ...[
                  const SizedBox(height: 4),
                  FilterChipRow<String>(
                    value: _type,
                    onChanged: (v) {
                      setState(() => _type = v);
                      _load();
                    },
                    options: const [
                      SegmentOption(value: 'all', label: 'All'),
                      SegmentOption(value: 'retail', label: 'Retail'),
                      SegmentOption(value: 'wholesale', label: 'Wholesale'),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: (dirtyCount == 0 || _saving) ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(dirtyCount == 0
                  ? 'Save rates'
                  : 'Save $dirtyCount rate${dirtyCount == 1 ? '' : 's'}'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _sheet == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return RefreshableList(
        onRefresh: _load,
        children: [
          EmptyState(
              icon: Icons.cloud_off_rounded,
              message: _error!,
              hint: 'Pull down to try again'),
        ],
      );
    }
    final sheet = _sheet;
    if (sheet == null || sheet.items.isEmpty) {
      return RefreshableList(
        onRefresh: _load,
        children: const [
          EmptyState(
            icon: Icons.inventory_2_outlined,
            message: 'No items found',
            hint: 'Add items in Stock on the web first',
          ),
        ],
      );
    }
    return RefreshableList(
      onRefresh: _load,
      children: [for (final item in sheet.items) _itemCard(sheet, item)],
    );
  }

  // Same colours as the web's size badge: big = blue, small = green,
  // egg = amber, anything else = grey.
  Widget _sizeBadge(String size) {
    final s = size.trim().toLowerCase();
    Color fg = AppColors.textSecondary;
    Color bg = AppColors.bgPage;
    if (s.contains('big') || s == 'b') {
      fg = AppColors.blue;
      bg = AppColors.blueLight;
    } else if (s.contains('small') || s == 's') {
      fg = AppColors.green;
      bg = AppColors.greenLight;
    } else if (s.contains('egg')) {
      fg = AppColors.amber;
      bg = AppColors.amberLight;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        size.trim().toUpperCase(),
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _itemCard(RateSheet sheet, RateItem item) {
    final saved = sheet.rates[item.id];
    final prev = sheet.previous[item.id];
    final unit = _unit[item.id] ?? 'kg';
    final dirty = _dirty(item);
    final v = _parsed(item.id);

    final String status;
    final Color statusColor;
    if (dirty) {
      status = 'Unsaved';
      statusColor = AppColors.amber;
    } else if (saved != null) {
      status = 'Saved';
      statusColor = AppColors.green;
    } else {
      status = 'Not set';
      statusColor = AppColors.textMuted;
    }

    String? prevText;
    if (prev != null) {
      prevText =
          'Previous ${_money.format(prev.rate)}/${prev.unit == 'piece' ? 'pc' : 'kg'} (${_shortDate(prev.date)})';
      if (v != null && v > 0 && prev.unit == unit) {
        final diff = v - prev.rate;
        if (diff.abs() > 0.0001) {
          prevText += '  ${diff > 0 ? '+' : '-'}${_money.format(diff.abs())}';
        }
      }
    }

    return Container(
      key: ValueKey('${_iso.format(_date)}-${item.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    if (item.size.trim().isNotEmpty) _sizeBadge(item.size),
                  ],
                ),
              ),
              Text(
                status,
                style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 12),
              ),
            ],
          ),
          if (_isAdmin)
            Text(
              item.type == 'wholesale' ? 'Wholesale' : 'Retail',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl[item.id],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    suffixText: unit == 'piece' ? '/pc' : '/kg',
                    hintText: '0.00',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SegmentedControl<String>(
                value: unit,
                dense: true,
                options: const [
                  SegmentOption(value: 'kg', label: 'kg'),
                  SegmentOption(value: 'piece', label: 'pc'),
                ],
                onChanged: (u) => setState(() => _unit[item.id] = u),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            prevText ?? 'No previous rate',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}