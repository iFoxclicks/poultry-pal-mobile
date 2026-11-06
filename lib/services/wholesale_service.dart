import '../models/wholesale_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';

/// Role-aware wholesale sales API (mirrors the two web wholesale-sales pages).
/// The server decides the mode: retail cashier -> 'cashier', wholesale
/// accountant -> 'accountant'; an admin picks one with [mode].
class WholesaleService {
  static Future<WholesaleListResult> load({String? mode}) async {
    final res = await ApiClient.get('/wholesale-entries', queryParams: {
      if (mode != null) 'mode': mode,
    });
    return WholesaleListResult.fromJson(
        res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Returns the server reply: {id, invoice, merged, warnings?}.
  static Future<Map<String, dynamic>> create(
      String mode, Map<String, dynamic> body) async {
    final res = await ApiClient.post('/wholesale-entries', {...body, 'mode': mode});
    return res is Map<String, dynamic> ? res : <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> update(
      String mode, String id, Map<String, dynamic> body) async {
    final res = await ApiClient.patch(
        '/wholesale-entries', {...body, 'id': id, 'mode': mode});
    return res is Map<String, dynamic> ? res : <String, dynamic>{};
  }

  static Future<void> delete(String mode, String id) async {
    await ApiClient.delete(
        '/wholesale-entries?id=${Uri.encodeQueryComponent(id)}&mode=$mode');
  }

  static Future<void> setMortality(
      String mode, String billNo, double birds, double weightKg) async {
    await ApiClient.patch('/wholesale-entries', {
      'action': 'mortality',
      'mode': mode,
      'billNo': billNo,
      'mortality': birds,
      'mortalityWeight': weightKg,
    });
  }

  // ── Reprice ────────────────────────────────────────────────────
  static Future<List<RepriceCandidate>> repricePreview(
      String date, List<RateChange> changes) async {
    final res = await ApiClient.post('/reprice', {
      'action': 'preview',
      'date': date,
      'changes': [for (final c in changes) c.toJson()],
    });
    return listOf(res, 'candidates')
        .whereType<Map>()
        .map((e) => RepriceCandidate.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static Future<RepriceResult> repriceApply(
      String date, List<RateChange> changes, List<String> keys) async {
    final res = await ApiClient.post('/reprice', {
      'action': 'apply',
      'date': date,
      'changes': [for (final c in changes) c.toJson()],
      'selected': keys,
    });
    final m = res is Map ? res : const {};
    return RepriceResult(
      updated: asDouble(m['updated']).toInt(),
      failed: listOf(m, 'failed').map((e) => e.toString()).toList(),
    );
  }
}
