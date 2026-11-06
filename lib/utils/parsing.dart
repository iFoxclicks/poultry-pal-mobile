// ──────────────────────────────────────────────────────────────────
// Tolerant JSON + date helpers.
//
// The backend stores documents that were written by both the web app and
// the mobile app over time, so a field can be missing, null, a number or a
// numeric string. A strict `(json['x'] ?? 0).toDouble()` or a plain
// `json['x'] ?? ''` throws on any of those surprises, and because one bad
// row used to abort the whole list, whole screens silently showed
// "no data". These helpers never throw.
// ──────────────────────────────────────────────────────────────────

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim()) ?? fallback;
  return fallback;
}

double? asDoubleOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '').trim());
  return null;
}

String asString(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  return v.toString();
}

String? asStringOrNull(dynamic v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty ? null : s;
}

bool asBool(dynamic v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is String) return v.toLowerCase() == 'true';
  if (v is num) return v != 0;
  return fallback;
}

/// Returns the list under [key], or an empty list if it is missing / not a list.
List<dynamic> listOf(dynamic res, String key) {
  if (res is Map && res[key] is List) return res[key] as List<dynamic>;
  return const [];
}

/// Parses the date formats used across the ERP:
///   dd/MM/yyyy (mobile bills), yyyy-MM-dd (web), or a full ISO timestamp.
/// Returns null when the value can't be understood.
DateTime? parseAppDate(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;

  if (s.contains('/')) {
    final p = s.split('/');
    if (p.length != 3) return null;
    final dd = int.tryParse(p[0]);
    final mm = int.tryParse(p[1]);
    final yy = int.tryParse(p[2].split(' ').first);
    if (dd == null || mm == null || yy == null) return null;
    return DateTime(yy, mm, dd);
  }

  final iso = DateTime.tryParse(s);
  if (iso != null) return DateTime(iso.year, iso.month, iso.day);
  return null;
}

/// Date-only comparison helper: is [d] within [from]..[to] (both inclusive, either may be null)?
bool dateInRange(DateTime? d, DateTime? from, DateTime? to) {
  if (from == null && to == null) return true;
  if (d == null) return false; // undated rows can't match a date filter
  final day = DateTime(d.year, d.month, d.day);
  if (from != null && day.isBefore(DateTime(from.year, from.month, from.day))) return false;
  if (to != null && day.isAfter(DateTime(to.year, to.month, to.day))) return false;
  return true;
}

/// Case-insensitive "does any of these fields contain the query" check.
bool matchesQuery(String query, Iterable<String?> fields) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return fields.any((f) => f != null && f.toLowerCase().contains(q));
}
