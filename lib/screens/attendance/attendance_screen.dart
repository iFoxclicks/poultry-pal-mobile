import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/models.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../services/api_client.dart';
import '../../theme.dart';
import '../../utils/parsing.dart';
import '../../utils/time_format.dart';
import '../../widgets/common.dart';
import 'advances_screen.dart';
import 'attendance_proof_dialog.dart';

/// ---------------------------------------------------------------------------
/// Service-layer contract (see data_services.dart):
///   AttendanceService.getToday({String? type, String? date})
///   AttendanceService.checkIn(String, {bool isHoliday, double? customRate,
///                                      String? date, String? status})
///   AttendanceService.checkOut(String, {String? date})
///   AttendanceService.markStatus(String, {required String date,
///                                         required String status})
///   AttendanceService.upsert(AttendanceRecord)
///   AttendanceService.getForEmployeeInMonth(String, int, int)
/// ---------------------------------------------------------------------------

// ── ISO date helpers (top-level so DateBar can reuse them) ──────────────────
String _todayIso() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String _shiftIso(String iso, int days) {
  final d = DateTime.parse(iso).add(Duration(days: days));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String _formatDdMmYyyy(String iso) {
  final p = iso.split('-');
  if (p.length != 3) return iso;
  return '${p[2]}-${p[1]}-${p[0]}';
}

int _toMinutes(String t) {
  if (t.isEmpty) return 0;
  final p = t.split(':');
  return (int.tryParse(p[0]) ?? 0) * 60 +
      (int.tryParse(p.length > 1 ? p[1] : '0') ?? 0);
}

String _nowHHmm() {
  final d = DateTime.now();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

// ── Status Color Helpers ───────────────────────────────────────────────────
Color _statusFg(String s) {
  switch (s) {
    case 'Present': return AppColors.green;
    case 'Late': return const Color(0xFFB45309);
    case 'Half Day': return const Color(0xFF7C3AED);
    case 'Paid Leave': return const Color(0xFF4338CA);
    case 'Unpaid Leave':
    case 'Absent': return const Color(0xFFBE185D);
    default: return AppColors.textSecondary;
  }
}

Color _statusBg(String s) {
  switch (s) {
    case 'Present': return AppColors.greenLight;
    case 'Late': return const Color(0xFFFEF3C7);
    case 'Half Day': return const Color(0xFFEDE9FE);
    case 'Paid Leave': return const Color(0xFFE0E7FF);
    case 'Unpaid Leave':
    case 'Absent': return const Color(0xFFFCE7F3);
    default: return AppColors.bgPage;
  }
}

bool _isLeaveStatus(String s) =>
    s == 'Paid Leave' || s == 'Unpaid Leave' || s == 'Absent';

// ── Shift config ────────────────────────────────────────────────────────────
class ShiftConfig {
  final String start;
  final String end;
  final int graceMinutes;
  final double halfDayMaxHours;

  const ShiftConfig({
    this.start = '09:00',
    this.end = '18:00',
    this.graceMinutes = 15,
    this.halfDayMaxHours = 4.5,
  });

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'graceMinutes': graceMinutes,
        'halfDayMaxHours': halfDayMaxHours,
      };

  factory ShiftConfig.fromJson(Map<String, dynamic> j) => ShiftConfig(
        start: j['start'] as String? ?? '09:00',
        end: j['end'] as String? ?? '18:00',
        graceMinutes: (j['graceMinutes'] as num?)?.toInt() ?? 15,
        halfDayMaxHours: (j['halfDayMaxHours'] as num?)?.toDouble() ?? 4.5,
      );

  static const _kKey = 'sambalam.attendanceShiftConfig';

  static Future<ShiftConfig> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_kKey);
      if (raw == null || raw.isEmpty) return const ShiftConfig();
      return ShiftConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const ShiftConfig();
    }
  }

  Future<void> save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kKey, jsonEncode(toJson()));
    } catch (_) {}
  }
}

/// The employee's own shift wins over the business shift (same as the web).
ShiftConfig _shiftFor(Employee? emp, ShiftConfig business) =>
    emp?.shift == null ? business : ShiftConfig.fromJson(emp!.shift!);

/// Auto-compute Present / Late / Half Day from check-in/out vs shift.
String _autoStatus(String checkIn, String? checkOut, ShiftConfig cfg) {
  if (checkIn.isEmpty) return 'Present';
  final inMin = _toMinutes(checkIn);
  final startMin = _toMinutes(cfg.start);

  if (checkOut == null || checkOut.isEmpty) {
    final lateBy = inMin - startMin;
    if (lateBy > cfg.halfDayMaxHours * 60) return 'Half Day';
    if (lateBy > cfg.graceMinutes) return 'Late';
    return 'Present';
  }

  final hours = (_toMinutes(checkOut) - inMin) / 60;
  if (hours > 0 && hours < cfg.halfDayMaxHours) return 'Half Day';
  if (inMin > startMin + cfg.graceMinutes) return 'Late';
  return 'Present';
}

// ── Shared layout building blocks ───────────────────────────────────────────

/// Small uppercase section label used across sheets and dialogs.
class _SectionLabel extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;
  const _SectionLabel(this.text,
      {this.padding = const EdgeInsets.only(bottom: 8)});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 10,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}

/// Soft grouped container used to give form dialogs a clear structure.
class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;
  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgPage.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.bgPage),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionLabel(title),
          child,
        ],
      ),
    );
  }
}

// ── Main screen ─────────────────────────────────────────────────────────────
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  List<Employee> _employees = [];
  List<AttendanceRecord> _records = [];
  bool _loading = true;
  String? _error;
  String? _actionEmployeeId;
  bool _markingAll = false;

  String _query = '';
  String _status = 'all'; // all | pending | in | done | leave
  String _business = 'retail';

  String _date = _todayIso();
  ShiftConfig _shift = const ShiftConfig();

  bool get _isAdmin => context.read<AuthProvider>().user?.isAdmin ?? false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    _shift = await ShiftConfig.load();
    if (!mounted) return;
    await _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final type = _isAdmin ? _business : null;
      final employees = await EmployeeService.getEmployees(type: type);
      final records = await AttendanceService.getToday(type: type, date: _date);
      if (!mounted) return;
      setState(() {
        _employees = [...employees]
          ..sort((a, b) =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _records = records;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            e is ApiException ? e.message : 'Could not load attendance');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  AttendanceRecord? _recordFor(String employeeId) {
    for (final r in _records) {
      if (r.employeeId == employeeId) return r;
    }
    return null;
  }

  List<Employee> get _visibleEmployees => _employees.where((e) {
        final r = _recordFor(e.id);
        switch (_status) {
          case 'pending':
            if (r != null) return false;
            break;
          case 'in':
            if (r == null || r.checkOut != null) return false;
            break;
          case 'done':
            if (r == null || r.checkOut == null) return false;
            break;
          case 'leave':
            if (r == null ||
                (r.status != 'Paid Leave' &&
                    r.status != 'Unpaid Leave' &&
                    r.status != 'Absent')) {
              return false;
            }
            break;
        }
        return matchesQuery(_query, [e.name, e.designation, e.phone]);
      }).toList();

  int _countStatus(String s) => _records.where((r) => r.status == s).length;

  // ── Check-in dialog ─────────────────────────────────────────────────────
  Future<({bool isHoliday, double? customRate})?> _showHolidayDialog(
      Employee emp) async {
    bool isHoliday = false;
    final rateController = TextEditingController();

    return showDialog<({bool isHoliday, double? customRate})>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Check In — ${emp.name}'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Worked on a Govt Holiday',
                        style: TextStyle(fontSize: 14)),
                    value: isHoliday,
                    onChanged: (val) => setDialogState(() {
                      isHoliday = val;
                      if (!val) rateController.clear();
                    }),
                  ),
                  if (isHoliday) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: rateController,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Rate for this day (₹)',
                        hintText: 'e.g. 1500 — normal rate: ₹${emp.salary}',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final rate = double.tryParse(rateController.text.trim());
                    Navigator.of(context).pop((
                      isHoliday: isHoliday,
                      customRate: isHoliday ? rate : null,
                    ));
                  },
                  child: const Text('Check In'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ── Actions ─────────────────────────────────────────────────────────────
  Future<void> _checkIn(Employee emp) async {
    final result = await _showHolidayDialog(emp);
    if (result == null) return;

    setState(() => _actionEmployeeId = emp.id);
    try {
      final status = _autoStatus(_nowHHmm(), null, _shiftFor(emp, _shift));
      await AttendanceService.checkIn(
        emp.id,
        isHoliday: result.isHoliday,
        customRate: result.customRate,
        date: _date,
        status: status,
      );
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _actionEmployeeId = null);
    }
  }

  Future<void> _checkOut(String employeeId) async {
    setState(() => _actionEmployeeId = employeeId);
    try {
      final existing = _recordFor(employeeId);
      if (existing != null && existing.checkIn.isNotEmpty) {
        final now = _nowHHmm();
        // Auto-calculate new status based on worked hours
        final newStatus = _autoStatus(existing.checkIn, now,
            _shiftFor(_employees.where((e) => e.id == employeeId).firstOrNull, _shift));

        await AttendanceService.checkOut(employeeId, date: _date);
        // Update the status to the newly calculated one
        await AttendanceService.markStatus(employeeId,
            date: _date, status: newStatus);
      } else {
        await AttendanceService.checkOut(employeeId, date: _date);
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _actionEmployeeId = null);
    }
  }

  Future<void> _markStatus(Employee emp, String status) async {
    setState(() => _actionEmployeeId = emp.id);
    try {
      await AttendanceService.markStatus(emp.id, date: _date, status: status);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _actionEmployeeId = null);
    }
  }

  /// Marks every employee who has no record for the selected date as Present.
  /// Existing check-ins, leaves and edits are never overwritten.
  Future<void> _markAllPresent() async {
    final pending = _employees.where((e) => _recordFor(e.id) == null).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Everyone is already marked for this date')),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark all present?'),
        content: Text(
          '${pending.length} unmarked staff will be marked Present on ${_formatDdMmYyyy(_date)}. '
          'Staff who are already marked will not be changed.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Mark all')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _markingAll = true);
    int done = 0;
    int failed = 0;
    // Small batches so we don't hit the server with every request at once
    for (var i = 0; i < pending.length; i += 5) {
      final batch = pending.skip(i).take(5);
      await Future.wait(batch.map((emp) async {
        try {
          await AttendanceService.markStatus(emp.id,
              date: _date, status: 'Present');
          done++;
        } catch (_) {
          failed++;
        }
      }));
    }
    await _load();
    if (!mounted) return;
    setState(() => _markingAll = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failed > 0
          ? 'Marked $done present, $failed failed'
          : 'Marked $done staff present'),
    ));
  }

  Future<void> _openMarkSheet(Employee emp) async {
    final existing = _recordFor(emp.id);
    final canCheckIn = existing == null;
    final canCheckOut = existing != null &&
        existing.checkIn.isNotEmpty &&
        (existing.checkOut == null || existing.checkOut!.isEmpty);

    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Header ─────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: AppColors.primaryLight,
                      child: Text(
                        emp.name.isNotEmpty ? emp.name[0].toUpperCase() : '?',
                        style: const TextStyle(
                            color: AppColors.primaryDark,
                            fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            emp.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          Text(
                            _formatDdMmYyyy(_date),
                            style: const TextStyle(
                                fontSize: 11.5, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    if (existing != null && existing.status.isNotEmpty)
                      StatusPill(
                        label: existing.status,
                        fg: _statusFg(existing.status),
                        bg: _statusBg(existing.status),
                      )
                    else
                      const Text(
                        'Not marked yet',
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ),

              // ── Time Summary Card ──────────────────────────────────
              if (existing != null &&
                  !existing.status.contains('Leave') &&
                  existing.checkIn.isNotEmpty)
                Container(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.bgPage,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Column(
                        children: [
                          const Text('Check In',
                              style: TextStyle(
                                  fontSize: 10, color: AppColors.textMuted)),
                          Text(fmt12(existing.checkIn),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 14)),
                        ],
                      ),
                      const Icon(Icons.arrow_forward_rounded,
                          size: 16, color: AppColors.textMuted),
                      Column(
                        children: [
                          const Text('Check Out',
                              style: TextStyle(
                                  fontSize: 10, color: AppColors.textMuted)),
                          Text(
                            existing.checkOut?.isNotEmpty == true
                                ? fmt12(existing.checkOut)
                                : '—',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                        ],
                      ),
                      if (existing.workingHours > 0)
                        Column(
                          children: [
                            const Text('Hours',
                                style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textMuted)),
                            Text('${existing.workingHours.toStringAsFixed(1)}h',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: AppColors.primaryDark)),
                          ],
                        ),
                    ],
                  ),
                ),

              const SizedBox(height: 8),

              // ── Actions ─────────────────────────────────────────────
              if (canCheckIn || canCheckOut || existing != null)
                const _SectionLabel('Actions',
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 2)),
              if (canCheckIn)
                ListTile(
                  leading:
                      const Icon(Icons.login_rounded, color: AppColors.green),
                  title: const Text('Check In now',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                      'Records current time & auto-calculates status'),
                  onTap: () => Navigator.pop(sheetCtx, '__checkin__'),
                ),
              if (canCheckOut)
                ListTile(
                  leading: const Icon(Icons.logout_rounded,
                      color: AppColors.primaryDark),
                  title: const Text('Check Out now',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle:
                      const Text('Records time & auto-calculates hours'),
                  onTap: () => Navigator.pop(sheetCtx, '__checkout__'),
                ),

              if (existing != null)
                ListTile(
                  leading: const Icon(Icons.edit_calendar_rounded,
                      color: AppColors.textSecondary),
                  title: const Text('Edit Times / Hours',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                      'Manually adjust check-in, check-out or status'),
                  onTap: () {
                    Navigator.pop(sheetCtx); // Close bottom sheet
                    _openEditSheet(emp, existing); // Open edit form
                  },
                ),

              if (canCheckIn || canCheckOut || existing != null)
                const Divider(height: 1),

              // ── Manual Override ─────────────────────────────────────
              const _SectionLabel('Mark leave / override',
                  padding: EdgeInsets.fromLTRB(20, 12, 20, 6)),
              for (final s in const [
                ('Present', Icons.check_circle_outline, AppColors.green),
                ('Paid Leave', Icons.beach_access_rounded, Color(0xFF4338CA)),
                ('Unpaid Leave', Icons.money_off_rounded, Color(0xFFBE185D)),
              ])
                ListTile(
                  leading: Icon(s.$2, color: s.$3, size: 20),
                  title: Text(s.$1,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  trailing: (existing?.status == s.$1)
                      ? const Icon(Icons.check_rounded,
                          color: AppColors.green, size: 18)
                      : null,
                  onTap: () => Navigator.pop(sheetCtx, s.$1),
                ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );

    if (action == null || !mounted) return;
    if (action == '__checkin__') {
      await _checkIn(emp);
    } else if (action == '__checkout__') {
      await _checkOut(emp.id);
    } else {
      await _markStatus(emp, action);
    }
  }

  /// Opens the edit form as a centered popup dialog.
  Future<void> _openEditSheet(Employee emp, AttendanceRecord? record) async {
    final result = await showDialog<AttendanceRecord>(
      context: context,
      builder: (_) => _EditAttendanceSheet(
        employee: emp,
        date: _date,
        existing: record,
        shift: _shift,
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _actionEmployeeId = emp.id);
    try {
      await AttendanceService.upsert(result);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _actionEmployeeId = null);
    }
  }

  Future<void> _openCalendar(Employee emp) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _AttendanceCalendarDialog(
        employee: emp,
        shift: _shift,
        onSaved: _load,
      ),
    );
    if (mounted) _load();
  }

  Future<void> _openShiftSettings() async {
    final updated = await showDialog<ShiftConfig>(
      context: context,
      builder: (_) => _ShiftSettingsDialog(initial: _shift),
    );
    if (updated == null || !mounted) return;
    await updated.save();
    if (!mounted) return;
    setState(() => _shift = updated);
  }

  // ── Build ───────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AuthProvider>().user?.isAdmin ?? false;
    final checkedInCount =
        _employees.where((e) => _recordFor(e.id) != null).length;
    final visible = _visibleEmployees;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff Attendance'),
        actions: [
          IconButton(
            tooltip: 'Advances',
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => AdvancesScreen(business: isAdmin ? _business : null))),
          ),
          IconButton(
            tooltip: 'Shift timing rules',
            onPressed: _openShiftSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Fixed header panel: scope, search, date, filters, totals ──
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(bottom: 10),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(bottom: BorderSide(color: AppColors.bgPage)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isAdmin)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedControl<String>(
                        value: _business,
                        dense: true,
                        options: const [
                          SegmentOption(value: 'retail', label: 'Retail'),
                          SegmentOption(
                              value: 'wholesale', label: 'Wholesale'),
                        ],
                        onChanged: (v) {
                          if (v == _business) return;
                          setState(() => _business = v);
                          _load();
                        },
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: SearchField(
                    hint: 'Search name, designation or phone',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: _DateBar(
                    value: _date,
                    onChanged: (v) {
                      setState(() => _date = v);
                      _load();
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: FilterChipRow<String>(
                    value: _status,
                    onChanged: (v) => setState(() => _status = v),
                    options: const [
                      SegmentOption(value: 'all', label: 'All'),
                      SegmentOption(value: 'pending', label: 'Not in'),
                      SegmentOption(value: 'in', label: 'In'),
                      SegmentOption(value: 'done', label: 'Out'),
                      SegmentOption(value: 'leave', label: 'Leave'),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: _SummaryStrip(
                    items: [
                      _SummaryItem('Present', _countStatus('Present'),
                          AppColors.green),
                      _SummaryItem('Late', _countStatus('Late'),
                          const Color(0xFFB45309)),
                      _SummaryItem('Half Day', _countStatus('Half Day'),
                          const Color(0xFF7C3AED)),
                      _SummaryItem('Paid Leave', _countStatus('Paid Leave'),
                          const Color(0xFF4338CA)),
                      _SummaryItem(
                          'Unpaid',
                          _countStatus('Unpaid Leave') +
                              _countStatus('Absent'),
                          const Color(0xFFBE185D)),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Scrollable staff list ─────────────────────────────────────
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshableList(
                    onRefresh: _load,
                    children: [
                      if (_error != null && _employees.isEmpty)
                        EmptyState(
                          icon: Icons.cloud_off_rounded,
                          message: _error!,
                          hint: 'Pull down to try again',
                        )
                      else if (_employees.isEmpty)
                        const EmptyState(
                          icon: Icons.badge_outlined,
                          message: 'No employees found',
                        )
                      else ...[
                        const SizedBox(height: 12),
                        _ProgressCard(
                          marked: checkedInCount,
                          total: _employees.length,
                          dateLabel: _formatDdMmYyyy(_date),
                          canMarkAll: _employees
                              .any((e) => _recordFor(e.id) == null),
                          markingAll: _markingAll,
                          onMarkAll: _markAllPresent,
                        ),
                        if (visible.isEmpty)
                          const EmptyState(
                            icon: Icons.search_off_rounded,
                            message: 'No staff match your filters',
                            hint: 'Try a different search or status',
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                            child: Text(
                              'Showing ${visible.length} of ${_employees.length} staff',
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textMuted),
                            ),
                          ),
                        for (final emp in visible)
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            child: _EmployeeRow(
                              emp: emp,
                              record: _recordFor(emp.id),
                              isBusy: _actionEmployeeId == emp.id,
                              onCheckIn: () => _checkIn(emp),
                              onCheckOut: () => _checkOut(emp.id),
                              onMark: () => _openMarkSheet(emp),
                              onMarkStatus: (status) =>
                                  _markStatus(emp, status),
                              onEdit: () =>
                                  _openEditSheet(emp, _recordFor(emp.id)),
                              onCalendar: () => _openCalendar(emp),
                              onProof: () {
                                final rec = _recordFor(emp.id);
                                if (rec != null) {
                                  showAttendanceProofDialog(context, rec);
                                }
                              },
                            ),
                          ),
                        const SizedBox(height: 16),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

// ── Date bar ────────────────────────────────────────────────────────────────
class _DateBar extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _DateBar({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final isToday = value == _todayIso();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.bgPage),
      ),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => onChanged(_shiftIso(value, -1)),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              onTap: () async {
                final parts = value.split('-');
                final picked = await showDatePicker(
                  context: context,
                  initialDate: DateTime(int.parse(parts[0]),
                      int.parse(parts[1]), int.parse(parts[2])),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (picked != null) {
                  onChanged(
                      '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.calendar_today_rounded,
                        size: 14, color: AppColors.textMuted),
                    const SizedBox(width: 8),
                    Text(
                      isToday
                          ? 'Today · ${_formatDdMmYyyy(value)}'
                          : _formatDdMmYyyy(value),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => onChanged(_shiftIso(value, 1)),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          if (!isToday)
            TextButton(
              onPressed: () => onChanged(_todayIso()),
              child: const Text('Today',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

// ── Summary strip (5 equal tiles, no horizontal scrolling) ──────────────────
class _SummaryItem {
  final String label;
  final int count;
  final Color color;
  const _SummaryItem(this.label, this.count, this.color);
}

class _SummaryStrip extends StatelessWidget {
  final List<_SummaryItem> items;
  const _SummaryStrip({required this.items});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Expanded(child: _SummaryTile(item: items[i])),
          if (i != items.length - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final _SummaryItem item;
  const _SummaryTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final color = item.color;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${item.count}',
            style: TextStyle(
                color: color, fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 2),
          Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: color, fontWeight: FontWeight.w600, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

// ── Progress card (marked count + bulk action) ──────────────────────────────
class _ProgressCard extends StatelessWidget {
  final int marked;
  final int total;
  final String dateLabel;
  final bool canMarkAll;
  final bool markingAll;
  final VoidCallback onMarkAll;

  const _ProgressCard({
    required this.marked,
    required this.total,
    required this.dateLabel,
    required this.canMarkAll,
    required this.markingAll,
    required this.onMarkAll,
  });

  @override
  Widget build(BuildContext context) {
    final progress = total == 0 ? 0.0 : marked / total;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.greenLight,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.groups_2_outlined,
                  color: AppColors.green, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$marked of $total staff marked on $dateLabel',
                  style: const TextStyle(
                      color: AppColors.green,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(
                    color: AppColors.green,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              color: AppColors.green,
              backgroundColor: Colors.white.withValues(alpha: 0.7),
            ),
          ),
          if (canMarkAll)
            Align(
              alignment: Alignment.centerRight,
              child: markingAll
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : TextButton.icon(
                      onPressed: onMarkAll,
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('Mark all present',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700)),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.green,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                    ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }
}

// ── Small labelled value used inside employee card ──────────────────────────
class _TimeStat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _TimeStat({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: color ?? Colors.black87),
        ),
      ],
    );
  }
}

// ── Employee row ────────────────────────────────────────────────────────────
class _EmployeeRow extends StatelessWidget {
  final Employee emp;
  final AttendanceRecord? record;
  final bool isBusy;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;
  final VoidCallback onMark;
  final ValueChanged<String> onMarkStatus;
  final VoidCallback onEdit;
  final VoidCallback onCalendar;
  final VoidCallback? onProof;

  const _EmployeeRow({
    required this.emp,
    required this.record,
    required this.isBusy,
    required this.onCheckIn,
    required this.onCheckOut,
    required this.onMark,
    required this.onMarkStatus,
    required this.onEdit,
    required this.onCalendar,
    this.onProof,
  });

  @override
  Widget build(BuildContext context) {
    final r = record;
    final status = r?.status ?? '';
    final isLeave = _isLeaveStatus(status);
    final hasCheckOut = r?.checkOut != null && r!.checkOut!.isNotEmpty;
    final canCheckIn = r == null;
    final canCheckOut = r != null && r.checkIn.isNotEmpty && !hasCheckOut;
    final showTimes = r != null && !isLeave && r.checkIn.isNotEmpty;
    final hasPhoto = r != null && (r.inPhotoId != null || r.outPhotoId != null);
    final hasTags = r != null && (hasPhoto || r.isHoliday);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── 1. Identity + status ─────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      color: AppColors.primaryLight, shape: BoxShape.circle),
                  child: Text(
                    emp.name.isNotEmpty ? emp.name[0].toUpperCase() : '?',
                    style: const TextStyle(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(emp.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 14.5)),
                      Text(emp.designation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isBusy)
                  const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                else if (status.isNotEmpty)
                  StatusPill(
                    label: status,
                    fg: _statusFg(status),
                    bg: _statusBg(status),
                  )
                else
                  const StatusPill(
                    label: 'Not marked',
                    fg: AppColors.textMuted,
                    bg: AppColors.bgPage,
                  ),
              ],
            ),
          ),

          // ── 2. Time details panel ────────────────────────────────────
          if (showTimes)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              decoration: BoxDecoration(
                color: AppColors.bgPage,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _TimeStat(
                    label: 'In',
                    value: fmt12(r.checkIn),
                    color: hasCheckOut ? null : AppColors.green,
                  ),
                  _TimeStat(
                    label: 'Out',
                    value: hasCheckOut ? fmt12(r.checkOut) : '—',
                  ),
                  if (r.workingHours > 0)
                    _TimeStat(
                      label: 'Hours',
                      value: '${r.workingHours.toStringAsFixed(1)}h',
                      color: AppColors.primaryDark,
                    ),
                ],
              ),
            ),

          // ── 3. Tags: proof + holiday ─────────────────────────────────
          if (hasTags)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (hasPhoto)
                    InkWell(
                      onTap: onProof,
                      borderRadius: BorderRadius.circular(20),
                      child: StatusPill(
                        label: r.locationMocked
                            ? 'Photo & location · mock!'
                            : 'Photo & location',
                        fg: r.locationMocked
                            ? AppColors.amber
                            : AppColors.primaryDark,
                        bg: r.locationMocked
                            ? AppColors.amberLight
                            : AppColors.primaryLight,
                      ),
                    ),
                  if (r.isHoliday)
                    StatusPill(
                      label: r.customRate != null
                          ? 'Holiday · ₹${r.customRate}'
                          : 'Holiday',
                      fg: AppColors.primaryDark,
                      bg: AppColors.primaryLight,
                    ),
                ],
              ),
            ),

          // ── 4. One-tap status buttons while not yet marked ───────────
          if (canCheckIn)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  for (final s in const [
                    ('Present', 'Present', AppColors.green),
                    ('Paid Leave', 'Paid Leave', Color(0xFF4338CA)),
                    ('Unpaid Leave', 'Unpaid', Color(0xFFBE185D)),
                  ]) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isBusy ? null : () => onMarkStatus(s.$1),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: s.$3,
                          side: BorderSide(color: s.$3.withValues(alpha: 0.4)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          s.$2,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    if (s.$1 != 'Unpaid Leave') const SizedBox(width: 6),
                  ],
                ],
              ),
            ),

          // ── 5. Footer: utilities left, primary actions right ─────────
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.bgPage),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 14, 10),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: isBusy ? null : onCalendar,
                  icon: const Icon(Icons.calendar_month_rounded, size: 20),
                  tooltip: 'Calendar',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.bgPage,
                    foregroundColor: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: isBusy ? null : onEdit,
                  icon: const Icon(Icons.edit_rounded, size: 20),
                  tooltip: 'Edit',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.bgPage,
                    foregroundColor: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                if (canCheckIn)
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: isBusy ? null : onCheckIn,
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: const Text('Check In',
                          style: TextStyle(fontSize: 12.5)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.green,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  )
                else if (canCheckOut) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: isBusy ? null : onMark,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: const Text('Change',
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: isBusy ? null : onCheckOut,
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Check Out',
                          style: TextStyle(fontSize: 12.5)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ] else
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: isBusy ? null : onMark,
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      label: const Text('Change Status',
                          style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Edit sheet (now shown as a centered popup dialog) ───────────────────────
class _EditAttendanceSheet extends StatefulWidget {
  final Employee employee;
  final String date;
  final AttendanceRecord? existing;
  final ShiftConfig shift;

  const _EditAttendanceSheet({
    required this.employee,
    required this.date,
    required this.existing,
    required this.shift,
  });

  @override
  State<_EditAttendanceSheet> createState() => _EditAttendanceSheetState();
}

class _EditAttendanceSheetState extends State<_EditAttendanceSheet> {
  late String _status;
  late String _checkIn;
  late String _checkOut;
  late String _hours;
  late bool _isHoliday;
  late String _customRate;
  late String _notes;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _status = e?.status ?? 'Present';
    _checkIn = e?.checkIn ?? '';
    _checkOut = e?.checkOut ?? '';
    _hours = (e?.workingHours ?? 0).toString();
    _isHoliday = e?.isHoliday ?? false;
    _customRate = e?.customRate?.toString() ?? '';
    _notes = e?.notes ?? '';
  }

  bool get _isLeave => _isLeaveStatus(_status);

  Future<void> _pickTime(bool isCheckIn) async {
    final current = isCheckIn ? _checkIn : _checkOut;
    final parts = (current.isEmpty ? _nowHHmm() : current).split(':');
    final picked = await showTimePicker(
      context: context,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
      initialTime:
          TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
    );
    if (picked == null) return;
    final v =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (isCheckIn) {
        _checkIn = v;
      } else {
        _checkOut = v;
      }
      if (_checkIn.isNotEmpty && _checkOut.isNotEmpty) {
        final mins = _toMinutes(_checkOut) - _toMinutes(_checkIn);
        if (mins > 0) _hours = (mins / 60).round().toString();
      }
      _status = _autoStatus(
          _checkIn, _checkOut, _shiftFor(widget.employee, widget.shift));
    });
  }

  void _save() {
    final hours = double.tryParse(_hours) ?? 0;
    final rate = double.tryParse(_customRate);
    final record = AttendanceRecord(
      id: widget.existing?.id ?? '',
      employeeId: widget.employee.id,
      employeeName: widget.employee.name,
      date: widget.date,
      checkIn: _isLeave ? '' : _checkIn,
      checkOut: _isLeave ? '' : _checkOut,
      status: _status,
      workingHours: hours,
      isHoliday: _isHoliday && !_isLeave,
      customRate: (_isHoliday && !_isLeave) ? rate : null,
      notes: _notes,
    );
    Navigator.of(context).pop(record);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header (fixed) ─────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: AppColors.primaryLight,
                    child: Text(
                      widget.employee.name.isNotEmpty
                          ? widget.employee.name[0].toUpperCase()
                          : '?',
                      style: const TextStyle(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.employee.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatDdMmYyyy(widget.date),
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // ── Scrollable body (grouped sections) ─────────────────────
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SectionCard(
                      title: 'Status',
                      child: DropdownButtonFormField<String>(
                        value: _status,
                        items: const [
                          DropdownMenuItem(
                              value: 'Present', child: Text('Present')),
                          DropdownMenuItem(value: 'Late', child: Text('Late')),
                          DropdownMenuItem(
                              value: 'Half Day', child: Text('Half Day')),
                          DropdownMenuItem(
                              value: 'Paid Leave', child: Text('Paid Leave')),
                          DropdownMenuItem(
                              value: 'Unpaid Leave',
                              child: Text('Unpaid Leave')),
                        ],
                        onChanged: (v) =>
                            setState(() => _status = v ?? 'Present'),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                    ),
                    if (!_isLeave) ...[
                      _SectionCard(
                        title: 'Timing',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _TimeField(
                                    label: 'Check In',
                                    value: _checkIn,
                                    onTap: () => _pickTime(true),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _TimeField(
                                    label: 'Check Out',
                                    value: _checkOut,
                                    onTap: () => _pickTime(false),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Text('Working Hours',
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 6),
                            TextFormField(
                              initialValue: _hours,
                              keyboardType: TextInputType.number,
                              onChanged: (v) => _hours = v,
                              decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                                isDense: true,
                                suffixText: 'h',
                                filled: true,
                                fillColor: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _SectionCard(
                        title: 'Holiday work',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text('Worked on a Govt Holiday',
                                  style: TextStyle(fontSize: 13)),
                              value: _isHoliday,
                              onChanged: (v) =>
                                  setState(() => _isHoliday = v),
                            ),
                            if (_isHoliday) ...[
                              const SizedBox(height: 6),
                              TextFormField(
                                initialValue: _customRate,
                                keyboardType: TextInputType.number,
                                onChanged: (v) => _customRate = v,
                                decoration: InputDecoration(
                                  labelText: 'Rate for this day (₹)',
                                  hintText:
                                      'Normal: ₹${widget.employee.salary}',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    _SectionCard(
                      title: 'Notes',
                      child: TextFormField(
                        initialValue: _notes,
                        onChanged: (v) => _notes = v,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                          hintText: 'Optional',
                          filled: true,
                          fillColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Actions (fixed footer) ─────────────────────────────────
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                      ),
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _TimeField(
      {required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: InputDecorator(
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
            ),
            child: Row(
              children: [
                const Icon(Icons.access_time_rounded,
                    size: 16, color: AppColors.textMuted),
                const SizedBox(width: 8),
                Text(value.isEmpty ? '—' : fmt12(value),
                    style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── Calendar dialog ─────────────────────────────────────────────────────────
class _AttendanceCalendarDialog extends StatefulWidget {
  final Employee employee;
  final ShiftConfig shift;
  final Future<void> Function() onSaved;

  const _AttendanceCalendarDialog({
    required this.employee,
    required this.shift,
    required this.onSaved,
  });

  @override
  State<_AttendanceCalendarDialog> createState() =>
      _AttendanceCalendarDialogState();
}

class _AttendanceCalendarDialogState extends State<_AttendanceCalendarDialog> {
  late DateTime _month;
  bool _loading = true;
  String? _error;
  List<AttendanceRecord> _records = [];
  String? _busyDate;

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
      final list = await AttendanceService.getForEmployeeInMonth(
          widget.employee.id, _month.year, _month.month);
      if (!mounted) return;
      setState(() => _records = list);
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            e is ApiException ? e.message : 'Could not load calendar');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  AttendanceRecord? _recordOn(String iso) {
    for (final r in _records) {
      if (r.date == iso) return r;
    }
    return null;
  }

  String _isoFor(int day) =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  /// Opens the edit form as a centered popup dialog.
  Future<void> _onDayTap(int day) async {
    final iso = _isoFor(day);
    final existing = _recordOn(iso);

    final result = await showDialog<AttendanceRecord>(
      context: context,
      builder: (_) => _EditAttendanceSheet(
        employee: widget.employee,
        date: iso,
        existing: existing,
        shift: widget.shift,
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busyDate = iso);
    try {
      await AttendanceService.upsert(result);
      await widget.onSaved();
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busyDate = null);
    }
  }

  Color _dayColor(String? status) {
    switch (status) {
      case 'Present':
        return AppColors.green;
      case 'Late':
        return const Color(0xFFB45309);
      case 'Half Day':
        return const Color(0xFF7C3AED);
      case 'Paid Leave':
        return const Color(0xFF4338CA);
      case 'Unpaid Leave':
      case 'Absent':
        return const Color(0xFFBE185D);
      default:
        return Colors.transparent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = first.weekday % 7; // Sunday = 0
    final total = leadingBlanks + daysInMonth;
    final rows = ((total + 6) ~/ 7);

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Header ─────────────────────────────────────────────
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.employee.name,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),

              // ── Month navigator ────────────────────────────────────
              Container(
                decoration: BoxDecoration(
                  color: AppColors.bgPage,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () {
                        setState(() => _month =
                            DateTime(_month.year, _month.month - 1, 1));
                        _load();
                      },
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text(
                      '${_month.year}-${_month.month.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    IconButton(
                      onPressed: () {
                        setState(() => _month =
                            DateTime(_month.year, _month.month + 1, 1));
                        _load();
                      },
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // ── Weekday header ──────────────────────────────────────
              Row(
                children: [
                  for (final d in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
                    Expanded(
                      child: Center(
                        child: Text(
                          d,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 4),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  child: Center(
                    child: Text(_error!,
                        style: const TextStyle(color: AppColors.textMuted)),
                  ),
                )
              else
                for (int row = 0; row < rows; row++)
                  Row(
                    children: [
                      for (int col = 0; col < 7; col++)
                        Expanded(
                          child: _buildDayCell(
                              row * 7 + col - leadingBlanks + 1, daysInMonth),
                        ),
                    ],
                  ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              const _Legend(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDayCell(int day, int daysInMonth) {
    if (day < 1 || day > daysInMonth) {
      return const SizedBox(height: 46);
    }
    final iso = _isoFor(day);
    final r = _recordOn(iso);
    final busy = _busyDate == iso;
    final color = _dayColor(r?.status);
    final isToday = iso == _todayIso();

    return Padding(
      padding: const EdgeInsets.all(2),
      child: InkWell(
        onTap: busy ? null : () => _onDayTap(day),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: color == Colors.transparent
                ? Colors.transparent
                : color.withValues(alpha: 0.14),
            border: Border.all(
              color: isToday
                  ? AppColors.primaryDark
                  : (color == Colors.transparent
                      ? AppColors.bgPage
                      : color.withValues(alpha: 0.5)),
              width: isToday ? 1.8 : 1,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: busy
              ? const Center(
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isToday ? FontWeight.w900 : FontWeight.w700),
                    ),
                    if (r != null)
                      Text(
                        r.status.replaceAll(' ', '\n'),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontSize: 7.5,
                          height: 1.05,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    const items = [
      ('Present', AppColors.green),
      ('Late', Color(0xFFB45309)),
      ('Half Day', Color(0xFF7C3AED)),
      ('Paid Leave', Color(0xFF4338CA)),
      ('Unpaid / Absent', Color(0xFFBE185D)),
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (final it in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: it.$2.withValues(alpha: 0.2),
                  border: Border.all(color: it.$2),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 4),
              Text(it.$1,
                  style: const TextStyle(
                      fontSize: 10, color: AppColors.textMuted)),
            ],
          ),
      ],
    );
  }
}

// ── Shift settings dialog ───────────────────────────────────────────────────
class _ShiftSettingsDialog extends StatefulWidget {
  final ShiftConfig initial;
  const _ShiftSettingsDialog({required this.initial});

  @override
  State<_ShiftSettingsDialog> createState() => _ShiftSettingsDialogState();
}

class _ShiftSettingsDialogState extends State<_ShiftSettingsDialog> {
  late String _start;
  late String _end;
  late int _grace;
  late double _halfDay;

  @override
  void initState() {
    super.initState();
    _start = widget.initial.start;
    _end = widget.initial.end;
    _grace = widget.initial.graceMinutes;
    _halfDay = widget.initial.halfDayMaxHours;
  }

  Future<void> _pickTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final p = current.split(':');
    final picked = await showTimePicker(
      context: context,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (picked == null) return;
    final v =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {
      if (isStart) {
        _start = v;
      } else {
        _end = v;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Shift Timing Rules'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionCard(
              title: 'Shift hours',
              child: Row(
                children: [
                  Expanded(
                    child: _TimeField(
                      label: 'Shift Start',
                      value: _start,
                      onTap: () => _pickTime(true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TimeField(
                      label: 'Shift End',
                      value: _end,
                      onTap: () => _pickTime(false),
                    ),
                  ),
                ],
              ),
            ),
            _SectionCard(
              title: 'Rules',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    initialValue: _grace.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Late grace period (minutes)',
                      border: OutlineInputBorder(),
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    onChanged: (v) => _grace = int.tryParse(v) ?? 0,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    initialValue: _halfDay.toString(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Half-day if worked hours below',
                      border: OutlineInputBorder(),
                      isDense: true,
                      suffixText: 'h',
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    onChanged: (v) => _halfDay = double.tryParse(v) ?? 4.5,
                  ),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.info_outline_rounded,
                    size: 14, color: AppColors.textMuted),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Check-in after shift start + grace → Late. Worked hours below '
                    'the half-day threshold → Half Day. Saved on this device.',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            Navigator.pop(
              context,
              ShiftConfig(
                start: _start,
                end: _end,
                graceMinutes: _grace,
                halfDayMaxHours: _halfDay,
              ),
            );
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primaryDark,
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}