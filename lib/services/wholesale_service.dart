import '../models/wholesale_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';
import 'draft_queue.dart';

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

  /// Returns the server reply: {id, invoice, merged, warnings?}. With no internet the
  /// sale is kept as a draft and the reply is {queued: true}.
  static Future<Map<String, dynamic>> create(String mode, Map<String, dynamic> body,
      {String summary = '', bool allowDraft = true}) async {
    final r = await DraftQueue.post(
      form: 'Wholesale sale',
      summary: summary,
      path: '/wholesale-entries',
      body: {...body, 'mode': mode},
      allowDraft: allowDraft,
    );
    if (r.queued) return <String, dynamic>{'queued': true};
    final res = r.data;
    return res is Map<String, dynamic> ? res : <String, dynamic>{};
  }

  /// Creates the customer straight away (web "Add New Customer" Save) so items can be added
  /// for them before the sale is saved. Returns the customer's name.
  static Future<String> addCustomer(String mode, String name) async {
    final res = await ApiClient.post(
        '/wholesale-entries', {'mode': mode, 'action': 'addCustomer', 'name': name});
    final n = res is Map<String, dynamic> ? asString(res['name']) : '';
    return n.isEmpty ? name : n;
  }

  /// Adds a Group Master item for a customer + slot (cashier mode).
  static Future<void> addGroup({
    required String party,
    required String slot,
    required String itemName,
    String itemCode = '',
    String stockType = '',
    double conversionPercent = 0,
    double rate = 0,
  }) async {
    await ApiClient.post('/wholesale-entries', {
      'mode': 'cashier',
      'action': 'addGroup',
      'party': party,
      'slot': slot,
      'itemName': itemName,
      'itemCode': itemCode,
      'stockType': stockType,
      'conversionPercent': conversionPercent,
      'rate': rate,
    });
  }

  /// Quick-adds a stock item (the web wholesale form's "Add New Stock"). [unit] is
  /// 'kg' | 'birds' | 'pcs'. Returns the stock id (an existing item is reused, not duplicated).
  static Future<String> addStock({
    required String name,
    String unit = 'kg',
    double birds = 0,
    double kg = 0,
  }) async {
    final res = await ApiClient.post('/stock', {
      'name': name,
      'unit': unit,
      'birdQty': birds,
      'kgQty': kg,
    });
    return res is Map<String, dynamic> ? asString(res['id']) : '';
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

  static Future<String?> setMortality(
      String mode, String billNo, double birds, double weightKg) async {
    final res = await ApiClient.patch('/wholesale-entries', {
      'action': 'mortality',
      'mode': mode,
      'billNo': billNo,
      'mortality': birds,
      'mortalityWeight': weightKg,
    });
    return res is Map ? res['stockWarning']?.toString() : null;
  }

  static Future<void> mergeBills(String mode, String a, String b) async {
    await ApiClient.patch('/wholesale-entries', {
      'action': 'merge',
      'mode': mode,
      'billNoA': a,
      'billNoB': b,
    });
  }

  static Future<void> saveCustomerRates(
      String mode, List<Map<String, dynamic>> rates) async {
    await ApiClient.patch('/wholesale-entries', {
      'action': 'customerRates',
      'mode': mode,
      'rates': rates,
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