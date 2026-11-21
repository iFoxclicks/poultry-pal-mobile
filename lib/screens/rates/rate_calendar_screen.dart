import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/rate_models.dart';
import '../../services/api_client.dart';
import '../../services/rate_service.dart';
import '../../theme.dart';

// Month calendar of every rate saved, like the web Rate Master's "Rate calendar".
// Tap a day to see its rates; "Open this date" returns that date to Rate Master.
class RateCalendarScreen extends StatefulWidget {
  final DateTime openDate;
  final String? type; // admin's retail / wholesale filter
  const RateCalendarScreen({super.key, required this.openDate, this.type});

  @override
  State<RateCalendarScreen> createState() => _RateCalendarScreenState();
}

class _RateCalendarScreenState extends State<RateCalendarScreen> {
  static final _iso = DateFormat('yyyy-MM-dd');
  static final _monthKey = DateFormat('yyyy-MM');
  static final _monthLabel = DateFormat('MMMM yyyy');
  static final _dayLabel = DateFormat('EEEE, dd-MM-yyyy');
  static const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  final _money =
      NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

  late DateTime _month = DateTime(widget.openDate.year, widget.openDate.month);
  late DateTime _selected = widget.openDate;
  final Map<String, RateCalendar> _cache = {};
  String _itemFilter = 'all';
  bool _loading = true;
  String? _error;

  RateCalendar? get _cal => _cache[_monthKey.format(_month)];

  @override
  void initState() {
    super.initState();
    _loadMonth();
  }

  Future<void> _loadMonth({bool force = false}) async {
    final key = _monthKey.format(_month);
    if (!force && _cache.containsKey(key)) {
      setState(() {
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cal = await RateService.getCalendar(key, type: widget.type);
      if (!mounted) return;
      _cache[key] = cal;
      if (key == _monthKey.format(_month)) setState(() => _loading = false);
    } on ApiException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _error = 'Could not load the calendar';
        _loading = false;
      });
    }
  }

  void _shiftMonth(int by) {
    setState(() => _month = DateTime(_month.year, _month.month + by));
    _loadMonth();
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _selected = DateTime(now.year, now.month, now.day);
    });
    _loadMonth();
  }

  RateItem? _item(String id) {
    for (final i in _cal?.items ?? const <RateItem>[]) {
      if (i.id == id) return i;
    }
    return null;
  }

  List<CalendarRate> _ratesOn(String iso) {
    final all = _cal?.byDate[iso] ?? const <CalendarRate>[];
    if (_itemFilter == 'all') return all;
    return all.where((r) => r.stockId == _itemFilter).toList();
  }

  String _unitText(String unit) => unit == 'piece' ? '/pc' : '/kg';

  // Clean date box: day number + a count pill ("All items"), or the day's rate
  // when one item is picked. The full list for a day shows under the calendar.
  Widget _cell(DateTime d) {
    final iso = _iso.format(d);
    final rates = _ratesOn(iso);
    final isSel = _iso.format(_selected) == iso;
    final isOpen = _iso.format(widget.openDate) == iso;
    final now = DateTime.now();
    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
    final has = rates.isNotEmpty;
    final single = _itemFilter != 'all';

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _selected = d),
      child: Container(
        margin: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: isSel
              ? AppColors.primary
              : has
                  ? AppColors.primaryLight
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isToday && !isSel
                ? AppColors.primary
                : isOpen && !isSel
                    ? AppColors.primary.withValues(alpha: 0.45)
                    : Colors.transparent,
            width: 1.4,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${d.day}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: isSel
                    ? Colors.white
                    : has
                        ? AppColors.textPrimary
                        : AppColors.textMuted,
              ),
            ),
            if (has) ...[
              const SizedBox(height: 2),
              Text(
                single ? '₹${rates.first.rate.toStringAsFixed(0)}' : '${rates.length}',
                maxLines: 1,
                style: TextStyle(
                  fontSize: single ? 11.5 : 10.5,
                  fontWeight: FontWeight.w800,
                  color: isSel ? Colors.white : AppColors.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _grid() {
    final lead = DateTime(_month.year, _month.month, 1).weekday % 7; // Sunday = 0
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++)
        _cell(DateTime(_month.year, _month.month, d)),
    ];
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 0.82,
      children: cells,
    );
  }

  // "SPRING BIRDS" -> "Spring Birds"
  String _title(String t) => t
      .trim()
      .split(RegExp(r'\s+'))
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');

  Widget _rateRow(CalendarRate r, {required bool last}) {
    final item = _item(r.stockId);
    final name = item == null ? 'Unknown item' : _title(item.name);
    final size = item?.size.trim() ?? '';
    final channel = (item != null && _isAdminView)
        ? (item.type == 'wholesale' ? 'Wholesale' : 'Retail')
        : '';
    final sub = [if (size.isNotEmpty) _title(size), if (channel.isNotEmpty) channel]
        .join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.border, width: 0.6)),
      ),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.inventory_2_outlined,
              size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub,
                      style: const TextStyle(
                          fontSize: 11.5, color: AppColors.textMuted)),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(_money.format(r.rate),
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppColors.primary)),
            Text(r.unit == 'piece' ? 'per piece' : 'per kg',
                style: const TextStyle(
                    fontSize: 10.5, color: AppColors.textMuted)),
          ],
        ),
      ]),
    );
  }

  Widget _dayList() {
    final rates = [..._ratesOn(_iso.format(_selected))];
    rates.sort((a, b) => (_item(a.stockId)?.name ?? '')
        .toLowerCase()
        .compareTo((_item(b.stockId)?.name ?? '').toLowerCase()));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Text(_dayLabel.format(_selected),
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.primaryLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('${rates.length} rate${rates.length == 1 ? '' : 's'}',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary)),
          ),
        ]),
        const SizedBox(height: 12),
        if (rates.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28),
            decoration: BoxDecoration(
              color: AppColors.bgPage,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: const Column(children: [
              Icon(Icons.event_busy_rounded,
                  size: 26, color: AppColors.textMuted),
              SizedBox(height: 6),
              Text('No rates were saved on this date.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
            ]),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              boxShadow: AppShadow.card,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < rates.length; i++)
                _rateRow(rates[i], last: i == rates.length - 1),
            ]),
          ),
      ],
    );
  }

  // The items list only holds both channels for admin; show the channel label then.
  bool get _isAdminView {
    final items = _cal?.items ?? const <RateItem>[];
    return items.any((i) => i.type == 'retail') &&
        items.any((i) => i.type == 'wholesale');
  }

  @override
  Widget build(BuildContext context) {
    final cal = _cal;
    final sameAsOpen = _iso.format(_selected) == _iso.format(widget.openDate);
    return Scaffold(
      appBar: AppBar(title: const Text('Rate calendar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Row(children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => _shiftMonth(-1),
            ),
            Expanded(
              child: Center(
                child: Text(_monthLabel.format(_month),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            ),
            TextButton(onPressed: _goToday, child: const Text('Today')),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => _shiftMonth(1),
            ),
          ]),
          if (cal != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DropdownButtonFormField<String>(
                value: cal.items.any((i) => i.id == _itemFilter)
                    ? _itemFilter
                    : 'all',
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Item', isDense: true),
                items: [
                  const DropdownMenuItem(value: 'all', child: Text('All items')),
                  for (final i in cal.items)
                    DropdownMenuItem(
                        value: i.id,
                        child: Text(i.displayName,
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _itemFilter = v ?? 'all'),
              ),
            ),
          if (cal != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${cal.totalRates} rate${cal.totalRates == 1 ? '' : 's'} saved on '
                '${cal.byDate.length} day${cal.byDate.length == 1 ? '' : 's'} this month',
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          Row(children: [
            for (final w in _weekdays)
              Expanded(
                child: Center(
                  child: Text(w.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted)),
                ),
              ),
          ]),
          const SizedBox(height: 4),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                Text(_error!, style: const TextStyle(color: AppColors.textMuted)),
                TextButton(
                    onPressed: () => _loadMonth(force: true),
                    child: const Text('Try again')),
              ]),
            )
          else
            _grid(),
          const Divider(height: 28),
          if (!_loading && _error == null) _dayList(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: sameAsOpen
                  ? null
                  : () => Navigator.of(context).pop(_selected),
              icon: const Icon(Icons.edit_calendar_rounded),
              label: Text(sameAsOpen ? 'Currently open date' : 'Open this date'),
            ),
          ),
        ),
      ),
    );
  }
}