import 'package:flutter/material.dart';
import '../theme.dart';

// Shared "Load, Box & Live Weights" popup — the mobile twin of the web <TareWeights/>.
//
// Turn ON "Multiply by No. of Box" and enter the load / box weight of ONE box:
// both are multiplied by the No. of Box (e.g. 3.5 kg box × 20 boxes = 70 kg).
// Used by every purchase and sales form (cashier, accountant, wholesale, driver).

String _tq(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

double _tn(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

class TareWeightsResult {
  final double box, load, noOfBox, birds;

  /// The weighing rows exactly as typed, in the web's `weighings` shape:
  /// {rows:[{load,birds,perBox,noOfTare,tare}], carry:{tare,load,birds,noOfTare},
  /// multiplyLoad, multiplyBox}. Null when nothing was entered. Saved with the
  /// purchase item so an edit can show the rows again.
  final Map<String, dynamic>? weighings;
  const TareWeightsResult(this.box, this.load, this.noOfBox, this.birds,
      [this.weighings]);

  /// Live (net) weight = Load − Box, never negative.
  double get live => (load - box) > 0 ? load - box : 0;
}

/// Opens the weights popup. Returns null when cancelled.
///
/// [carry*] are the values already typed in the form; they are added to the new
/// weighings and can be cleared inside the popup.
Future<TareWeightsResult?> showTareWeightsSheet(
  BuildContext context, {
  bool birdsPerBox = false,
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
    builder: (_) => TareWeightsSheet(
      birdsPerBox: birdsPerBox,
      carryBox: carryBox,
      carryLoad: carryLoad,
      carryBirds: birdsPerBox ? carryBirds : 0,
      carryNoOfBox: carryNoOfBox,
      initialWeighings: initialWeighings,
    ),
  );
}

/// Compact "Weights" button + one-line summary, dropped under the weight fields.
class TareWeightsButton extends StatelessWidget {
  final VoidCallback onPressed;
  final double load, box, noOfBox;
  final String label;
  const TareWeightsButton({
    super.key,
    required this.onPressed,
    this.load = 0,
    this.box = 0,
    this.noOfBox = 0,
    this.label = 'Weights (× boxes)',
  });

  @override
  Widget build(BuildContext context) {
    final has = load > 0 || box > 0;
    return Row(children: [
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.scale_rounded, size: 16),
        label: Text(label),
        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          has
              ? 'Load ${_tq(load)} · Box ${_tq(box)}'
                  '${noOfBox > 0 ? ' · ${_tq(noOfBox)} box' : ''}'
              : '',
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
      ),
    ]);
  }
}

class _WeightRowCtl {
  final load = TextEditingController();
  final noOfBox = TextEditingController();
  final perBox = TextEditingController();
  final box = TextEditingController();
  void dispose() {
    load.dispose();
    noOfBox.dispose();
    perBox.dispose();
    box.dispose();
  }
}

class TareWeightsSheet extends StatefulWidget {
  final bool birdsPerBox;
  final double carryBox, carryLoad, carryBirds, carryNoOfBox;

  /// Saved weighing rows (web `weighings` shape). When given, they are shown
  /// as separate weighings instead of one "Already entered" line.
  final Map<String, dynamic>? initialWeighings;
  const TareWeightsSheet({
    super.key,
    required this.birdsPerBox,
    required this.carryBox,
    required this.carryLoad,
    required this.carryBirds,
    required this.carryNoOfBox,
    this.initialWeighings,
  });

  @override
  State<TareWeightsSheet> createState() => _TareWeightsSheetState();
}

class _TareWeightsSheetState extends State<TareWeightsSheet> {
  final List<_WeightRowCtl> _rows = [_WeightRowCtl()];
  late double _cBox = widget.carryBox;
  late double _cLoad = widget.carryLoad;
  late double _cBirds = widget.carryBirds;
  late double _cNoOfBox = widget.carryNoOfBox;
  // Load and Box weight each have their own switch. ON = the value typed is
  // for ONE box and is multiplied by No. of Box; OFF = the value is the total.
  // Typical use: Load = total (OFF), Box weight = per box (ON).
  bool _multiplyLoad = true;
  bool _multiplyBox = true;
  bool get _multiply => _multiplyLoad || _multiplyBox;
  int? _focusRow;

  // "Already entered" values are editable: one field each, kept in sync with _c*.
  late final _cBirdsCtl = TextEditingController(text: _cBirds > 0 ? _tq(_cBirds) : '');
  late final _cNoOfBoxCtl = TextEditingController(text: _cNoOfBox > 0 ? _tq(_cNoOfBox) : '');
  late final _cLoadCtl = TextEditingController(text: _cLoad > 0 ? _tq(_cLoad) : '');
  late final _cBoxCtl = TextEditingController(text: _cBox > 0 ? _tq(_cBox) : '');

  Widget _carryField(TextEditingController c, String label, ValueChanged<double> onVal,
      {bool whole = false}) {
    return TextField(
      controller: c,
      keyboardType: TextInputType.numberWithOptions(decimal: !whole),
      textAlign: TextAlign.right,
      decoration: InputDecoration(labelText: label, isDense: true, filled: true, fillColor: Colors.white),
      onChanged: (v) => setState(() {
        final d = double.tryParse(v.trim()) ?? 0;
        onVal(d < 0 ? 0 : d);
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _restore(widget.initialWeighings);
  }

  static String _ts(dynamic v) {
    final d = v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return d == 0 ? '' : _tq(d);
  }

  static double _td(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  void _restore(Map<String, dynamic>? w) {
    final rows = w?['rows'];
    if (w == null || rows is! List || rows.isEmpty) return;
    for (final r in _rows) {
      r.dispose();
    }
    _rows.clear();
    for (final raw in rows) {
      if (raw is! Map) continue;
      final r = _WeightRowCtl();
      r.load.text = _ts(raw['load']);
      r.noOfBox.text = _ts(raw['noOfTare']);
      r.perBox.text = _ts(raw['perBox']);
      r.box.text = _ts(raw['tare']);
      _rows.add(r);
    }
    if (_rows.isEmpty) _rows.add(_WeightRowCtl());
    final c = w['carry'];
    if (c is Map) {
      _cBox = _td(c['tare']);
      _cLoad = _td(c['load']);
      _cBirds = widget.birdsPerBox ? _td(c['birds']) : 0;
      _cNoOfBox = _td(c['noOfTare']);
    }
    _multiplyLoad = w['multiplyLoad'] == true;
    _multiplyBox = w['multiplyBox'] == true;
  }

  /// Rows as typed, for saving with the purchase item. Null when empty.
  Map<String, dynamic>? _weighingsJson() {
    final any = _rows.any((r) =>
            r.load.text.trim().isNotEmpty ||
            r.noOfBox.text.trim().isNotEmpty ||
            r.perBox.text.trim().isNotEmpty ||
            r.box.text.trim().isNotEmpty) ||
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
            'perBox': r.perBox.text.trim(),
            'noOfTare': r.noOfBox.text.trim(),
            'tare': r.box.text.trim(),
          }
      ],
      'carry': {
        'tare': _cBox,
        'load': _cLoad,
        'birds': widget.birdsPerBox ? _cBirds : 0,
        'noOfTare': _cNoOfBox,
      },
      'multiplyLoad': _multiplyLoad,
      'multiplyBox': _multiplyBox,
    };
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  double _rowLoad(_WeightRowCtl r) =>
      _tn(r.load) * (_multiplyLoad ? _tn(r.noOfBox) : 1);
  double _rowBox(_WeightRowCtl r) =>
      _tn(r.box) * (_multiplyBox ? _tn(r.noOfBox) : 1);
  double _rowBirds(_WeightRowCtl r) =>
      widget.birdsPerBox ? _tn(r.noOfBox) * _tn(r.perBox) : 0;

  double get _totalLoad => _cLoad + _rows.fold(0.0, (s, r) => s + _rowLoad(r));
  double get _totalBox => _cBox + _rows.fold(0.0, (s, r) => s + _rowBox(r));
  double get _totalNoOfBox =>
      _cNoOfBox + _rows.fold(0.0, (s, r) => s + _tn(r.noOfBox));
  double get _totalBirds =>
      _cBirds + _rows.fold(0.0, (s, r) => s + _rowBirds(r));
  double get _totalLive =>
      (_totalLoad - _totalBox) > 0 ? _totalLoad - _totalBox : 0;

  // New row copies No. of Box, Birds/Box and Box weight from the row above,
  // so for repeated weighings only the Load needs typing.
  void _addRow() => setState(() {
        final nr = _WeightRowCtl();
        if (_rows.isNotEmpty) {
          final last = _rows.last;
          nr.noOfBox.text = last.noOfBox.text;
          nr.perBox.text = last.perBox.text;
          nr.box.text = last.box.text;
        }
        _rows.add(nr);
        _focusRow = _rows.length - 1;
      });

  void _removeRow(int i) {
    final r = _rows[i];
    setState(() {
      if (_rows.length > 1) {
        _rows.removeAt(i);
      } else {
        r.load.clear();
        r.noOfBox.clear();
        r.perBox.clear();
        r.box.clear();
      }
    });
    if (!_rows.contains(r)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
    }
  }

  Widget _f(TextEditingController c, String label,
      {bool whole = false,
      bool autofocus = false,
      ValueChanged<String>? onSubmitted}) {
    return TextField(
      controller: c,
      autofocus: autofocus,
      keyboardType: TextInputType.numberWithOptions(decimal: !whole),
      textAlign: TextAlign.right,
      decoration: InputDecoration(labelText: label, isDense: true),
      onChanged: (_) => setState(() {}),
      onSubmitted: onSubmitted,
    );
  }

  Widget _ro(String label, String v) => InputDecorator(
        decoration: InputDecoration(labelText: label, isDense: true),
        child: Align(
          alignment: Alignment.centerRight,
          child: Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
      );

  Widget _rowCard(int i) {
    final r = _rows[i];
    final last = i == _rows.length - 1;
    final hasLoad = r.load.text.trim().isNotEmpty;
    final live = hasLoad ? (_rowLoad(r) - _rowBox(r)) : 0.0;
    final rb = _rowBirds(r);
    return Container(
      key: ObjectKey(r),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        Row(children: [
          Text('Weighing ${i + 1}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline_rounded,
                size: 20, color: AppColors.danger),
            onPressed: () => _removeRow(i),
          ),
        ]),
        Row(children: [
          Expanded(
              child: _f(r.load, _multiplyLoad ? 'Load / box (kg)' : 'Load total (kg)',
                  autofocus: _focusRow == i, onSubmitted: (_) {
            // Done after typing a load = start the next weighing
            if (last && r.load.text.trim().isNotEmpty) _addRow();
          })),
          const SizedBox(width: 10),
          Expanded(child: _f(r.noOfBox, 'No. of Box', whole: true)),
        ]),
        if (widget.birdsPerBox) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _f(r.perBox, 'Birds / Box', whole: true)),
            const SizedBox(width: 10),
            Expanded(child: _ro('Birds', rb > 0 ? _tq(rb) : '-')),
          ]),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: _f(r.box, _multiplyBox ? 'Box wt / box (kg)' : 'Box total (kg)',
                  onSubmitted: (_) {
            if (last) _addRow();
          })),
          const SizedBox(width: 10),
          Expanded(
              child: _ro('Live (kg)', hasLoad ? _tq(live > 0 ? live : 0) : '-')),
        ]),
        if ((_multiplyLoad && _tn(r.load) > 0) ||
            (_multiplyBox && _tn(r.box) > 0))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                _tn(r.noOfBox) > 0
                    ? 'Load ${_tq(_rowLoad(r))} kg · Box ${_tq(_rowBox(r))} kg  (× ${_tq(_tn(r.noOfBox))} box)'
                    : 'Enter No. of Box to calculate',
                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _tot(String k, String v, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(
                      fontSize: bold ? 14 : 13,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                      color: AppColors.textSecondary))),
          Text(v,
              style: TextStyle(
                  fontSize: bold ? 17 : 13,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: color ?? AppColors.textPrimary)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final tooHigh = _totalLoad > 0 && _totalBox > _totalLoad;
    final hasCarry = _cLoad > 0 ||
        _cBox > 0 ||
        _cNoOfBox > 0 ||
        (widget.birdsPerBox && _cBirds > 0) ||
        _cLoadCtl.text.isNotEmpty ||
        _cBoxCtl.text.isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
            child: Row(children: [
              const Expanded(
                child: Text('Load, Box & Live Weights',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop()),
            ]),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              children: [
                Text(
                  _multiply
                      ? '${_multiplyLoad ? 'Load is per box' : 'Load is total'}, '
                          '${_multiplyBox ? 'Box weight is per box' : 'Box weight is total'} '
                          '(per-box values are multiplied by No. of Box). Live = Load − Box.'
                      : 'Add one weighing at a time. Live = Load − Box.',
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                if (hasCarry)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 10),
                    decoration: BoxDecoration(
                        color: AppColors.bgPage,
                        borderRadius: BorderRadius.circular(10)),
                    child: Column(children: [
                      Row(children: [
                        const Expanded(
                          child: Text('Already entered (editable)',
                              style: TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Clear the already entered values',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 20, color: AppColors.danger),
                          onPressed: () => setState(() {
                            _cLoad = 0;
                            _cBox = 0;
                            _cBirds = 0;
                            _cNoOfBox = 0;
                            _cBirdsCtl.clear();
                            _cNoOfBoxCtl.clear();
                            _cLoadCtl.clear();
                            _cBoxCtl.clear();
                          }),
                        ),
                      ]),
                      Row(children: [
                        if (widget.birdsPerBox) ...[
                          Expanded(
                              child: _carryField(_cBirdsCtl, 'Birds',
                                  (v) => _cBirds = v,
                                  whole: true)),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                            child: _carryField(_cNoOfBoxCtl, 'Boxes',
                                (v) => _cNoOfBox = v,
                                whole: true)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _carryField(
                                _cLoadCtl, 'Load', (v) => _cLoad = v)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: _carryField(
                                _cBoxCtl, 'Box wt', (v) => _cBox = v)),
                      ]),
                    ]),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    for (final t in [
                      (
                        'Load per box',
                        _multiplyLoad,
                        (bool v) => setState(() => _multiplyLoad = v),
                      ),
                      (
                        'Box wt per box',
                        _multiplyBox,
                        (bool v) => setState(() => _multiplyBox = v),
                      ),
                    ])
                      Expanded(
                        child: Container(
                          margin: EdgeInsets.only(
                              right: t.$1 == 'Load per box' ? 8 : 0),
                          padding: const EdgeInsets.only(left: 10),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Text(t.$1,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12)),
                            ),
                            Switch(
                              value: t.$2,
                              onChanged: t.$3,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                          ]),
                        ),
                      ),
                  ]),
                ),
                for (var i = 0; i < _rows.length; i++) _rowCard(i),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _addRow,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add row'),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(12)),
                  child: Column(children: [
                    _tot('Total Load Weight', '${_tq(_totalLoad)} kg'),
                    if (widget.birdsPerBox)
                      _tot('Total No. of Birds', _tq(_totalBirds)),
                    _tot('Total No. of Box', _tq(_totalNoOfBox)),
                    _tot('Total Box Weight', '− ${_tq(_totalBox)} kg'),
                    const Divider(height: 14),
                    _tot('Total Live Weight', '${_tq(_totalLive)} kg',
                        bold: true, color: AppColors.primary),
                    if (tooHigh)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                            'Total box weight is more than the load weight - please check the entries.',
                            style:
                                TextStyle(fontSize: 12, color: AppColors.danger)),
                      ),
                  ]),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(TareWeightsResult(
                      _totalBox,
                      _totalLoad,
                      _totalNoOfBox,
                      widget.birdsPerBox ? _totalBirds : 0,
                      _weighingsJson())),
                  child: const Text('Apply'),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
