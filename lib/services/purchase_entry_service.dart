import '../models/purchase_models.dart';
import 'api_client.dart';
import 'draft_queue.dart';

/// Role-aware Purchase API (mirrors the web Purchase page). The server decides
/// what each role may see/do: a retail cashier works with retail purchases, a
/// wholesale accountant with wholesale purchases, and an admin picks one via
/// [scope] / [channel].
class PurchaseEntryService {
  static Future<PurchaseListResult> load({String? scope}) async {
    final res = await ApiClient.get('/purchases', queryParams: {
      'view': 'entries',
      if (scope != null) 'scope': scope,
    });
    return PurchaseListResult.fromJson(res);
  }

  /// Returns the invoice / bill number assigned by the server (may be empty).
  /// With no internet the purchase is kept as a draft and `queued` is true.
  static Future<({String invoice, bool queued})> create(
      String channel, Map<String, dynamic> body,
      {String summary = '', bool allowDraft = true}) async {
    final r = await DraftQueue.post(
      form: 'Purchase',
      summary: summary,
      path: '/purchases',
      body: {...body, 'channel': channel},
      allowDraft: allowDraft,
    );
    if (r.queued) return (invoice: '', queued: true);
    final res = r.data;
    return (invoice: res is Map ? (res['invoice']?.toString() ?? '') : '', queued: false);
  }

  static Future<void> update(
      String channel, String id, Map<String, dynamic> body) async {
    await ApiClient.patch('/purchases', {...body, 'id': id, 'channel': channel});
  }

  /// Changes only the cutting rates of one wholesale bill; the server recalculates it.
  static Future<void> saveCuttingRates(
      String id, List<Map<String, dynamic>> rates) async {
    await ApiClient.patch(
        '/purchases', {'id': id, 'action': 'cuttingRates', 'rates': rates});
  }

  static Future<void> delete(String channel, String id) async {
    await ApiClient.delete(
        '/purchases?id=${Uri.encodeQueryComponent(id)}&channel=$channel');
  }

  /// Fetches the employee master list. Used to populate role-specific
  /// dropdowns (Drivers on the wholesale purchase form) with values that
  /// aren't yet attached to any previous purchase.
  ///
  /// The web pulls this from `getEmployees()` — the same list that powers the
  /// Employees page. Change the path below if your backend exposes it
  /// somewhere other than `/employees`.
  static Future<List<Map<String, dynamic>>> loadEmployees() async {
    final res = await ApiClient.get('/employees');
    final dynamic raw = res is Map
        ? (res['data'] ?? res['employees'] ?? res['items'] ?? const [])
        : res;
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList(growable: false);
  }
}