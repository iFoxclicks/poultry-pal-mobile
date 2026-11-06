// Attendance times are STORED as 24-hour "HH:mm" (India time) so the web
// <input type="time"> and the late / working-hours maths keep working.
// Use fmt12() only when SHOWING a stored time to the user.
//
//   fmt12('15:52') -> '3:52 PM'
//   fmt12('09:05') -> '9:05 AM'
//   fmt12('00:10') -> '12:10 AM'
//   fmt12('')      -> ''
String fmt12(String? t) {
  if (t == null) return '';
  final s = t.trim();
  if (s.isEmpty) return '';
  // Already has AM/PM — leave it alone.
  if (RegExp(r'(am|pm)', caseSensitive: false).hasMatch(s)) return s;
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
  if (m == null) return s;
  final h = int.parse(m.group(1)!);
  final min = m.group(2)!;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$min ${h >= 12 ? 'PM' : 'AM'}';
}
