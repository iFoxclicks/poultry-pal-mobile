import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';
import 'tare_weights_sheet.dart' show TareWeightsResult;

// Bill-style weighing sheet for the Wholesale Accountant SALES form — the mobile twin of the
// web <TareWeightsSection simple billTable />.
//
// The paper bill records every weighing as "Box | Load Wt", two weighings side by side.
// Here each table row holds two weighings (1 2 / 3 4 / ...). Empty weight, Total Boxes and
// Birds are typed ONCE in the Total card. Result uses the same `weighings` JSON shape as the
// web (rows / carry / multiplyLoad / multiplyBox / totalBoxes) so both apps read each other.

String _q(double v) {
  final r = (v * 100).round() / 100;
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString();
}

double _n(String s) => double.tryParse(s.trim()) ?? 0;
double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
String _s(dynamic v) {
  final x = _d(v);
  return x == 0 ? '' : _q(x);
}

Future<TareWeightsResult?> showBillWeighingSheet(
  BuildContext context, {
  double carryBox = 0,
  double carryLoad = 0,
  double carryBirds = 0,
  double carryNoOfBox = 0,
  Map<String, dynamic>? initialWeighings,
}) {
  return showModalBottomSheet<TareWeightsResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => BillWeighingSheet(
      carryBox: carryBox,
      carryLoad: carryLoad,
      carryBirds: carryBirds,
      carryNoOfBox: carryNoOfBox,
      initialWeighings: initialWeighings,
    ),
  );
}

class _BillRow {
  final box = TextEditingController();
  final load = TextEditingController();
  final boxFocus = FocusNode();
  final loadFocus = FocusNode();
  bool _disposed = false;

  /// Set by the sheet so a blur-time change (3 decimals / cleared Box) redraws the totals.
  VoidCallback? refresh;

  _BillRow() {
    loadFocus.addListener(_onLoadFocus);
  }

  // Same as the web weighing table: a Load is shown with 3 decimals (87 -> 87.000) once the cell is
  // left, and leaving a row's Load empty removes the Box typed for it (unless focus just moved to
  // that row's Box). Checked after the frame so the focus move has settled.
  void _onLoadFocus() {
    if (loadFocus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || loadFocus.hasFocus) return;
      final t = load.text.trim();
      if (t.isEmpty) {
        if (!boxFocus.hasFocus && box.text.isNotEmpty) {
          box.clear();
          refresh?.call();
        }
        return;
      }
      final v = double.tryParse(t);
      if (v == null) return;
      final f = v.toStringAsFixed(3);
      if (f != load.text) {
        load.text = f;
        refresh?.call();
      }
    });
  }

  void dispose() {
    _disposed = true;
    loadFocus.removeListener(_onLoadFocus);
    box.dispose();
    load.dispose();
    boxFocus.dispose();
    loadFocus.dispose();
  }
}

class BillWeighingSheet extends StatefulWidget {
  final double carryBox, carryLoad, carryBirds, carryNoOfBox;
  final Map<String, dynamic>? initialWeighings;
  const BillWeighingSheet({
    super.key,
    this.carryBox = 0,
    this.carryLoad = 0,
    this.carryBirds = 0,
    this.carryNoOfBox = 0,
    this.initialWeighings,
  });

  @override
  State<BillWeighingSheet> createState() => _BillWeighingSheetState();
}

class _BillWeighingSheetState extends State<BillWeighingSheet> {
  final List<_BillRow> _rows = [];
  // Values that are not part of a typed row (older entries / typed totals).
  double _cBox = 0, _cLoad = 0, _cBirds = 0, _cNoOfBox = 0;
  final _totalBoxes = TextEditingController();
  final _empty = TextEditingController();
  final _birds = TextEditingController();

  @override
  void initState() {
    super.initState();
    final w = widget.initialWeighings;
    final rows = w?['rows'];
    if (w != null && rows is List && rows.isNotEmpty) {
      for (final raw in rows) {
        if (raw is! Map) continue;
        final r = _BillRow();
        r.box.text = _s(raw['noOfTare']);
        r.load.text = _s(raw['load']);
        _rows.add(r);
      }
      final c = w['carry'];
      if (c is Map) {
        _cBox = _d(c['tare']);
        _cLoad = _d(c['load']);
        _cBirds = _d(c['birds']);
        _cNoOfBox = _d(c['noOfTare']);
      }
      _totalBoxes.text = '${w['totalBoxes'] ?? ''}';
    } else {
      _cBox = widget.carryBox;
      _cLoad = widget.carryLoad;
      _cBirds = widget.carryBirds;
      _cNoOfBox = widget.carryNoOfBox;
    }
    if (_rows.isEmpty) _rows.add(_BillRow());
    _syncTotalFields();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _totalBoxes.dispose();
    _empty.dispose();
    _birds.dispose();
    super.dispose();
  }

  // ── totals ──
  double get _rowsLoad => _rows.fold(0.0, (s, r) => s + _n(r.load.text));
  double get _rowsBoxes => _rows.fold(0.0, (s, r) => s + _n(r.box.text));
  double get _totalLoad => _cLoad + _rowsLoad;
  double get _totalNoOfBox => _cNoOfBox + _rowsBoxes;
  double get _totalLive => (_totalLoad - _cBox) > 0 ? _totalLoad - _cBox : 0;
  double? get _boxesLeft {
    final tb = _n(_totalBoxes.text);
    return tb > 0 ? tb - _totalNoOfBox : null;
  }

  // Empty / Birds fields show the running value unless the user is typing in them.
  void _syncTotalFields() {
    _empty.text = _cBox > 0 ? _q(_cBox) : '';
    _birds.text = _cBirds > 0 ? _q(_cBirds) : '';
  }

  void _addRow() {
    setState(() {
      final last = _rows.last;
      final nr = _BillRow();
      final tb = _n(_totalBoxes.text);
      if (tb > 0) {
        final rem = (tb - _totalNoOfBox) > 0 ? tb - _totalNoOfBox : 0.0;
        final lastN = _n(last.box.text);
        final v = rem > 0 ? (lastN > 0 && lastN < rem ? lastN : rem) : 0.0;
        nr.box.text = v > 0 ? _q(v) : '';
      } else {
        nr.box.text = last.box.text;
      }
      _rows.add(nr);
    });
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _rows.last.loadFocus.requestFocus());
  }

  void _removeRow(int i) {
    final r = _rows[i];
    setState(() {
      if (_rows.length > 1) {
        _rows.removeAt(i);
      } else {
        r.box.clear();
        r.load.clear();
      }
    });
    if (!_rows.contains(r)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
    }
  }

  // Typed Empty / Birds totals: carry = typed − what the rows add (rows hold none here).
  void _onEmpty(String v) =>
      setState(() => _cBox = v.trim().isEmpty ? 0 : _n(v).clamp(0, double.infinity).toDouble());
  void _onBirds(String v) =>
      setState(() => _cBirds = v.trim().isEmpty ? 0 : _n(v).clamp(0, double.infinity).toDouble());

  void _onLoadSubmitted(int i) {
    final r = _rows[i];
    if (i < _rows.length - 1) {
      _rows[i + 1].loadFocus.requestFocus();
      return;
    }
    final left = _boxesLeft;
    if (r.load.text.trim().isEmpty || (left != null && left <= 0)) {
      FocusScope.of(context).unfocus();
      return;
    }
    _addRow();
  }

  Map<String, dynamic>? _json() {
    final any = _rows.any((r) =>
            r.box.text.trim().isNotEmpty || r.load.text.trim().isNotEmpty) ||
        _cLoad > 0 ||
        _cBox > 0 ||
        _cNoOfBox > 0 ||
        _cBirds > 0;
    if (!any) return null;
    return {
      'rows': [
        for (final r in _rows)
          {
            'load': r.load.text.trim(),
            'birds': '',
            'perBox': '',
            'noOfTare': r.box.text.trim(),
            'tare': '',
          }
      ],
      'carry': {
        'tare': _cBox,
        'load': _cLoad,
        'birds': _cBirds,
        'noOfTare': _cNoOfBox,
      },
      'multiplyLoad': false,
      'multiplyBox': false,
      'totalBoxes': _totalBoxes.text.trim(),
    };
  }

  void _apply() {
    final boxes = _totalNoOfBox > 0 ? _totalNoOfBox : _n(_totalBoxes.text);
    Navigator.pop(
      context,
      TareWeightsResult(_cBox, _totalLoad, boxes, _cBirds, _json()),
    );
  }

  // ── UI helpers ──
  InputDecoration _dec(String label, {String? hint}) {
    OutlineInputBorder ob(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      labelStyle: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: ob(AppColors.border),
      enabledBorder: ob(AppColors.border),
      focusedBorder: ob(AppColors.primary, 1.6),
    );
  }

  Widget _stat(String label, String value, {Color? color, bool strong = false}) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          decoration: BoxDecoration(
              color: AppColors.bgPage, borderRadius: BorderRadius.circular(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(value,
                style: TextStyle(
                    fontSize: strong ? 17 : 15,
                    fontWeight: FontWeight.w800,
                    color: color ?? AppColors.textPrimary)),
          ]),
        ),
      );

  // One weighing per row: big touch targets, labelled fields, 44dp delete button.
  Widget _weighingTile(int i) {
    final r = _rows[i];
    r.refresh ??= () {
      if (mounted) setState(() {});
    };
    final hasData = r.box.text.isNotEmpty || r.load.text.isNotEmpty;
    final canRemove = _rows.length > 1 || hasData;
    InputDecoration rowDec(String label, String hint) => _dec(label, hint: hint)
        .copyWith(
            hintStyle: TextStyle(color: AppColors.textMuted.withOpacity(0.45)),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 15));
    void selectAll(TextEditingController c) => c.selection =
        TextSelection(baseOffset: 0, extentOffset: c.text.length);

    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
              color: AppColors.bgPage, shape: BoxShape.circle),
          child: Text('${i + 1}',
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary)),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: TextField(
            controller: r.box,
            focusNode: r.boxFocus,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onTap: () => selectAll(r.box),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => r.loadFocus.requestFocus(),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            decoration: rowDec('Box', '0'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: TextField(
            controller: r.load,
            focusNode: r.loadFocus,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            onTap: () => selectAll(r.load),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _onLoadSubmitted(i),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            decoration: rowDec('Load wt (kg)', '0.00'),
          ),
        ),
        SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            padding: EdgeInsets.zero,
            onPressed: canRemove ? () => _removeRow(i) : null,
            icon: Icon(Icons.close_rounded,
                size: 22,
                color: canRemove ? AppColors.danger : AppColors.border),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _boxesLeft;
    final boxesTxt = left == null
        ? ''
        : left < 0
            ? '${_q(-left)} over'
            : '${_q(left)} left';
    final avgWith = _totalNoOfBox > 0 && _totalLoad > 0
        ? (_totalLoad / _totalNoOfBox).toStringAsFixed(3)
        : '—';
    final avgWithout = _totalNoOfBox > 0 && _cBox > 0
        ? (_cBox / _totalNoOfBox).toStringAsFixed(3)
        : '—';
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.94,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        builder: (ctx, scroll) => Column(children: [
          const SizedBox(height: 8),
          Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                  color: AppColors.border, borderRadius: BorderRadius.circular(4))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
            child: Row(children: [
              const Icon(Icons.scale_rounded, size: 18, color: AppColors.indigo),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Weighing (bill)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                // ── Total card ──
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(children: [
                    Row(children: [
                      _stat('Total load (kg)', _totalLoad > 0 ? _q(_totalLoad) : '—'),
                      const SizedBox(width: 8),
                      _stat('Total live (kg)', _totalLoad > 0 ? _q(_totalLive) : '—',
                          color: AppColors.indigo, strong: true),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _empty,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: _dec('Empty (kg)'),
                          onChanged: _onEmpty,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _totalBoxes,
                          keyboardType: TextInputType.number,
                          decoration: _dec('Total boxes',
                              hint: _totalNoOfBox > 0 ? _q(_totalNoOfBox) : '0'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _birds,
                          keyboardType: TextInputType.number,
                          decoration: _dec('Total birds', hint: '0'),
                          onChanged: _onBirds,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: Text('Avg box wt (with birds): $avgWith',
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textSecondary)),
                      ),
                      Expanded(
                        child: Text('Avg box wt (without): $avgWithout',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textSecondary)),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  const Text('WEIGHINGS',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .4,
                          color: AppColors.textSecondary)),
                  const Spacer(),
                  if (boxesTxt.isNotEmpty)
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (left ?? 0) < 0
                            ? AppColors.dangerLight
                            : AppColors.blueLight,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text('Boxes: $boxesTxt',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: (left ?? 0) < 0
                                  ? AppColors.danger
                                  : AppColors.blue)),
                    ),
                ]),
                const SizedBox(height: 10),
                for (var k = 0; k < _rows.length; k++) _weighingTile(k),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _addRow,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Add row',
                        style:
                            TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Tip: after the last Load tap Next/Enter — a new row opens with the remaining boxes filled in.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                onPressed: _apply,
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    minimumSize: const Size.fromHeight(50)),
                child: Text(
                    'Apply · Live ${_q(_totalLive)} kg'
                    '${_totalNoOfBox > 0 ? ' · ${_q(_totalNoOfBox)} box' : ''}'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}