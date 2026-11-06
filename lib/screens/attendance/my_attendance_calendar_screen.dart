import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/time_format.dart';

/// Read-only month calendar for the logged-in employee: shows which days
/// they were present / late / half day / on leave / absent.
class MyAttendanceCalendarScreen extends StatefulWidget {
  final String employeeId;
  final String employeeName;

  const MyAttendanceCalendarScreen({
    super.key,
    required this.employeeId,
    required this.employeeName,
  });

  @override
  State<MyAttendanceCalendarScreen> createState() =>
      _MyAttendanceCalendarScreenState();
}

class _MyAttendanceCalendarScreenState
    extends State<MyAttendanceCalendarScreen> {
  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  late DateTime _month;
  bool _loading = true;
  String? _error;
  List<AttendanceRecord> _records = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await SelfAttendanceService.month(_month.year, _month.month);
      if (!mounted) return;
      setState(() => _records = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load your attendance.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta, 1));
    _load();
  }

  String _isoFor(int day) =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  AttendanceRecord? _recordOn(String iso) {
    for (final r in _records) {
      if (r.date == iso) return r;
    }
    return null;
  }

  bool _isAbsent(String? s) =>
      s == 'Absent' || s == 'Unpaid Leave';

  Color _color(String? status) {
    switch (status) {
      case 'Present':
        return AppColors.green;
      case 'Late':
        return const Color(0xFFB45309);
      case 'Half Day':
        return const Color(0xFF7C3AED);
      case 'Paid Leave':
        return const Color(0xFF4338CA);
      case 'Absent':
      case 'Unpaid Leave':
        return const Color(0xFFBE185D);
      default:
        return Colors.transparent;
    }
  }

  int _count(bool Function(String s) test) =>
      _records.where((r) => test(r.status)).length;

  void _showDay(int day) {
    final iso = _isoFor(day);
    final r = _recordOn(iso);
    final parts = iso.split('-');
    final pretty = '${parts[2]}-${parts[1]}-${parts[0]}';

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pretty,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 10),
            if (r == null)
              const Text('No attendance recorded for this day.',
                  style: TextStyle(color: AppColors.textMuted))
            else ...[
              Text(r.status,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: _color(r.status))),
              const SizedBox(height: 10),
              Row(children: [
                _info('Check in', r.checkIn.isEmpty ? '—' : fmt12(r.checkIn)),
                const SizedBox(width: 12),
                _info('Check out',
                    (r.checkOut ?? '').isEmpty ? '—' : fmt12(r.checkOut)),
              ]),
              if (r.workingHours > 0) ...[
                const SizedBox(height: 10),
                Text('Working hours: ${r.workingHours.toStringAsFixed(1)} h',
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
              ],
              if (r.notes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('Note: ${r.notes}',
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _info(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.bgPage,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11.5)),
              const SizedBox(height: 2),
              Text(value,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = first.weekday % 7; // Sunday = 0
    final rows = (leadingBlanks + daysInMonth + 6) ~/ 7;

    final present = _count((s) => s == 'Present' || s == 'Late');
    final half = _count((s) => s == 'Half Day');
    final leave = _count((s) => s == 'Paid Leave');
    final absent = _count(_isAbsent);

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(title: const Text('Attendance Calendar')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                boxShadow: AppShadow.card,
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => _changeMonth(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        '${_monthNames[_month.month - 1]} ${_month.year}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      IconButton(
                        onPressed: () => _changeMonth(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final d in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                        Expanded(
                          child: Center(
                            child: Text(d,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: AppColors.textMuted)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 60),
                      child: CircularProgressIndicator(),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 30),
                      child: Column(
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          OutlinedButton(
                              onPressed: _load, child: const Text('Retry')),
                        ],
                      ),
                    )
                  else
                    for (int row = 0; row < rows; row++)
                      Row(
                        children: [
                          for (int col = 0; col < 7; col++)
                            Expanded(
                              child: _dayCell(
                                  row * 7 + col - leadingBlanks + 1,
                                  daysInMonth),
                            ),
                        ],
                      ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (!_loading && _error == null)
              Row(
                children: [
                  _summary('Present', present, AppColors.green),
                  _summary('Half day', half, const Color(0xFF7C3AED)),
                  _summary('Leave', leave, const Color(0xFF4338CA)),
                  _summary('Absent', absent, const Color(0xFFBE185D)),
                ],
              ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 14,
              runSpacing: 8,
              children: const [
                _LegendDot('Present', AppColors.green),
                _LegendDot('Late', Color(0xFFB45309)),
                _LegendDot('Half Day', Color(0xFF7C3AED)),
                _LegendDot('Paid Leave', Color(0xFF4338CA)),
                _LegendDot('Absent', Color(0xFFBE185D)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary(String label, int n, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: c.withOpacity(0.10),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            children: [
              Text('$n',
                  style: TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 18, color: c)),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(
                      fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
        ),
      );

  Widget _dayCell(int day, int daysInMonth) {
    if (day < 1 || day > daysInMonth) return const SizedBox(height: 46);

    final iso = _isoFor(day);
    final r = _recordOn(iso);
    final c = _color(r?.status);
    final now = DateTime.now();
    final isToday = _month.year == now.year &&
        _month.month == now.month &&
        day == now.day;

    return Padding(
      padding: const EdgeInsets.all(2),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showDay(day),
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: r == null ? Colors.transparent : c.withOpacity(0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isToday
                  ? AppColors.primary
                  : (r == null ? Colors.transparent : c.withOpacity(0.5)),
              width: isToday ? 2 : 1,
            ),
          ),
          child: Text(
            '$day',
            style: TextStyle(
              fontWeight: r == null ? FontWeight.w500 : FontWeight.w800,
              fontSize: 13,
              color: r == null ? AppColors.textPrimary : c,
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final String label;
  final Color color;
  const _LegendDot(this.label, this.color);

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(
                  fontSize: 12, color: AppColors.textSecondary)),
        ],
      );
}