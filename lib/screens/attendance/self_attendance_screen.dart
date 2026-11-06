import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import '../../services/api_client.dart';
import '../../services/auth_provider.dart';
import '../../services/data_services.dart';
import '../../theme.dart';
import '../../utils/time_format.dart';
import '../auth/login_screen.dart';
import 'camera_capture_screen.dart';
import 'my_attendance_calendar_screen.dart';

/// Home screen for users with role "employee": check in / check out with a
/// selfie, stamped with the phone's GPS location.
class SelfAttendanceScreen extends StatefulWidget {
  const SelfAttendanceScreen({super.key});

  @override
  State<SelfAttendanceScreen> createState() => _SelfAttendanceScreenState();
}

class _SelfAttendanceScreenState extends State<SelfAttendanceScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _data;

  // Live clock — ticks once a second while this screen is visible.
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await SelfAttendanceService.today();
      if (mounted) setState(() => _data = d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load today\'s attendance.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppColors.red : null,
    ));
  }

  /// Shows a dialog asking the user to turn on location (GPS) and, if they
  /// accept, opens the phone's location settings page.
  Future<bool?> _showLocationServiceDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Location is off'),
        content: const Text(
          'Location (GPS) must be turned on to record attendance. '
          'Tap "Enable" to open your phone\'s location settings and switch it on.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enable'),
          ),
        ],
      ),
    );
  }

  /// Returns the current position, or null (after telling the user why).
  Future<Position?> _getPosition() async {
    // 1. Location service (GPS) must be on. If off, ask the user to enable it.
    if (!await Geolocator.isLocationServiceEnabled()) {
      final enable = await _showLocationServiceDialog();
      if (enable == true) {
        await Geolocator.openLocationSettings();
        _toast('Turn on location, then tap again to check in/out.');
      }
      return null;
    }

    // 2. Check and request location permission.
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      _toast('Location permission is required to record attendance.', error: true);
      return null;
    }
    if (perm == LocationPermission.deniedForever) {
      _toast('Location is blocked. Enable it for this app in phone Settings.', error: true);
      await Geolocator.openAppSettings();
      return null;
    }

    // 3. Read the current position.
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (_) {
      _toast('Could not get your location. Move to an open area and try again.', error: true);
      return null;
    }
  }

  Future<void> _punch(String type) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Check permission up-front so the prompt doesn't appear after the photo.
      if (await Geolocator.checkPermission() == LocationPermission.denied) {
        if (await Geolocator.requestPermission() == LocationPermission.denied) {
          _toast('Location permission is required to record attendance.', error: true);
          return;
        }
      }

      // In-app camera (no gallery, no external camera app).
      final bytes = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const CameraCaptureScreen(),
        ),
      );
      if (bytes == null) return; // closed without taking a photo

      // Read the location right after the photo so both belong to the same moment.
      final pos = await _getPosition();
      if (pos == null) return;

      if (!mounted) return;
      final ok = await _confirm(type, bytes, pos);
      if (ok != true) return;

      await SelfAttendanceService.punch(
        type: type,
        photoBase64: base64Encode(bytes),
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
        mocked: pos.isMocked,
      );
      _toast(type == 'in' ? 'Checked in' : 'Checked out');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message, error: true);
      if (e.statusCode == 409) await _load();
    } catch (_) {
      _toast('Something went wrong. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm(String type, Uint8List bytes, Position pos) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(type == 'in' ? 'Confirm check in' : 'Confirm check out'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Image.memory(bytes, height: 240, fit: BoxFit.cover),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.location_on_rounded,
                    size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}'
                    '  (±${pos.accuracy.round()} m)',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Retake'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    final nav = Navigator.of(context);
    await context.read<AuthProvider>().logout();
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  /// Helper to convert YYYY-MM-DD to DD-MM-YYYY.
  String _formatDdMmYyyy(String? isoDate) {
    if (isoDate == null || isoDate.isEmpty) return '';
    final parts = isoDate.split('-');
    if (parts.length != 3) return isoDate; // Fallback if format is unexpected
    return '${parts[2]}-${parts[1]}-${parts[0]}';
  }

  /// Live HH:MM:SS AM/PM string.
  String _fmtClock(DateTime dt) {
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    final ap = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$m:$s $ap';
  }

  /// First letters of up to two words, for the avatar circle.
  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final emp = _data?['employee'] as Map<String, dynamic>?;
    final record = _data?['record'] as Map<String, dynamic>?;
    final checkedIn =
        record != null && (record['checkIn'] ?? '').toString().isNotEmpty;
    final checkedOut =
        record != null && (record['checkOut'] ?? '').toString().isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.bgPage,
      appBar: AppBar(
        title: const Text('My Attendance'),
        actions: [
          IconButton(
            tooltip: 'My calendar',
            icon: const Icon(Icons.calendar_month_rounded),
            onPressed: (emp?['id'] ?? '').toString().isEmpty
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => MyAttendanceCalendarScreen(
                        employeeId: emp!['id'].toString(),
                        employeeName: (emp['name'] ?? '').toString(),
                      ),
                    )),
          ),
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 100),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _errorCard()
            else ...[
              _heroCard(emp, record, checkedIn, checkedOut),
              const SizedBox(height: 18),
              _timeCards(record, checkedIn, checkedOut),
              const SizedBox(height: 22),
              _actionArea(record, checkedIn, checkedOut),
              const SizedBox(height: 18),
              _footerHint(),
            ],
          ],
        ),
      ),
    );
  }

  // ─────────────────────────── Sections ───────────────────────────

  Widget _heroCard(
    Map<String, dynamic>? emp,
    Map<String, dynamic>? record,
    bool checkedIn,
    bool checkedOut,
  ) {
    final name = emp?['name']?.toString() ?? '';
    final designation = (emp?['designation'] ?? '').toString();

    // Status pill data
    late final String statusText;
    late final IconData statusIcon;
    if (!checkedIn) {
      statusText = 'Not checked in';
      statusIcon = Icons.schedule_rounded;
    } else if (!checkedOut) {
      statusText = 'Working';
      statusIcon = Icons.play_circle_fill_rounded;
    } else {
      statusText = 'Complete';
      statusIcon = Icons.check_circle_rounded;
    }

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar + name + designation
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: Colors.white.withOpacity(0.22),
                child: Text(
                  _initials(name),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (designation.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          designation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.82),
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Status pill
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.18),
              borderRadius: BorderRadius.circular(50),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, color: Colors.white, size: 14),
                const SizedBox(width: 5),
                Text(
                  statusText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Divider(color: Colors.white.withOpacity(0.18), height: 1),
          const SizedBox(height: 14),
          // Date + live clock
          Row(
            children: [
              Expanded(
                child: _heroMeta(
                  label: 'Today',
                  value: _formatDdMmYyyy(_data?['date']?.toString()),
                  align: CrossAxisAlignment.start,
                ),
              ),
              _heroMeta(
                label: 'Current time',
                value: _fmtClock(_now),
                align: CrossAxisAlignment.end,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroMeta({
    required String label,
    required String value,
    required CrossAxisAlignment align,
  }) {
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.72),
            fontSize: 11,
            letterSpacing: 0.4,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value.isEmpty ? '—' : value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _timeCards(
    Map<String, dynamic>? record,
    bool checkedIn,
    bool checkedOut,
  ) {
    return Row(
      children: [
        Expanded(
          child: _timeCard(
            label: 'Check In',
            time: checkedIn ? record!['checkIn'].toString() : null,
            icon: Icons.login_rounded,
            accent: AppColors.green,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _timeCard(
            label: 'Check Out',
            time: checkedOut ? record!['checkOut'].toString() : null,
            icon: Icons.logout_rounded,
            accent: AppColors.primaryDark,
          ),
        ),
      ],
    );
  }

  Widget _timeCard({
    required String label,
    required String? time,
    required IconData icon,
    required Color accent,
  }) {
    final hasTime = time != null && time.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadow.card,
        border: Border.all(
          color: hasTime ? accent.withOpacity(0.28) : const Color(0xFFEDEDED),
          width: 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: (hasTime ? accent : Colors.grey).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: hasTime ? accent : Colors.grey,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            hasTime ? fmt12(time) : '—',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: hasTime ? const Color(0xFF111111) : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionArea(
    Map<String, dynamic>? record,
    bool checkedIn,
    bool checkedOut,
  ) {
    if (!checkedIn && record == null) {
      return _bigButton(
        'Check In',
        Icons.login_rounded,
        AppColors.green,
        () => _punch('in'),
      );
    }
    if (checkedIn && !checkedOut) {
      return _bigButton(
        'Check Out',
        Icons.logout_rounded,
        AppColors.primaryDark,
        () => _punch('out'),
      );
    }

    final msg = record != null && !checkedIn
        ? 'Today is marked as ${record['status']}.'
        : 'Attendance complete for today.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.green.withOpacity(0.14),
            AppColors.greenLight,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.green.withOpacity(0.30)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: AppColors.green,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'All done',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: Color(0xFF111111),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  msg,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bigButton(
    String label,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return Container(
      height: 64,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color, Color.lerp(color, Colors.black, 0.22)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: _busy ? null : onTap,
          child: Center(
            child: _busy
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: Colors.white, size: 22),
                      const SizedBox(width: 10),
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _footerHint() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.info_outline_rounded,
            size: 14, color: AppColors.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'A selfie and your location are recorded each time you check in or out.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _errorCard() {
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: AppShadow.card,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.red.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.error_outline_rounded,
                  color: AppColors.red, size: 28),
            ),
            const SizedBox(height: 14),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}