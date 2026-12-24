import '../models/driver_sale_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';
import 'offline_store.dart';

/// Wholesale deliveries entered by a Driver on the phone. They are only DRAFTS
/// until the wholesale accountant bills them — nothing reaches stock or accounts here.
class DriverSaleService {
  /// Driver: own entries (+ dropdown options).
  static Future<DriverSaleList> loadMine() async {
    try {
      final res = await ApiClient.get('/driver-sales');
      await OfflineStore.write('cache_driver_sales', res);
      return DriverSaleList.fromJson(res);
    } catch (e) {
      // A real server refusal is passed on; a timeout still uses the cache.
      if (e is ApiException && !e.temporary) rethrow;
      // No network: reuse the last list + dropdown options so the form still opens.
      final cached = await OfflineStore.read('cache_driver_sales');
      if (cached == null) rethrow;
      return DriverSaleList.fromJson(cached);
    }
  }

  /// Driver: submit a new delivery entry.
  static Future<String> submit(Map<String, dynamic> body, {String? key}) async {
    final res = await ApiClient.post('/driver-sales', body, idempotencyKey: key);
    return res is Map ? (res['id'] ?? '').toString() : '';
  }

  /// Driver: withdraw an entry that is still pending.
  static Future<void> cancel(String id) async {
    await ApiClient.patch('/driver-sales', {'id': id, 'action': 'cancel'});
  }

  /// Driver: edit an entry that is still pending.
  static Future<void> update(String id, Map<String, dynamic> entry) async {
    await ApiClient.patch('/driver-sales', {'id': id, 'action': 'update', 'entry': entry});
  }

  /// Driver: report dead birds (count + weight) against one of my sales/bills.
  /// The server saves it on the entry and on the wholesale bill with that bill no.
  /// Returns how many wholesale bill rows were updated (0 = not billed yet / bill no not found).
  static Future<int> setMortality(String id, String billNo, double birds, double weightKg) async {
    final res = await ApiClient.patch('/driver-sales', {
      'id': id,
      'billNo': billNo,
      'action': 'mortality',
      'mortality': birds,
      'mortalityWeight': weightKg,
    });
    return res is Map ? asDouble(res['billUpdated']).toInt() : 0;
  }

  /// Driver: delete an entry that is still pending.
  static Future<void> delete(String id) async {
    await ApiClient.patch('/driver-sales', {'id': id, 'action': 'delete'});
  }

  /// Accountant / admin: all entries (pass status 'pending' for the to-do list).
  static Future<List<DriverSaleDraft>> loadForReview({String? status}) async {
    final res = await ApiClient.get('/driver-sales', queryParams: {
      if (status != null) 'status': status,
    });
    return listOf(res, 'drafts')
        .whereType<Map<String, dynamic>>()
        .map(DriverSaleDraft.fromJson)
        .toList();
  }

  /// Accountant / admin: reject a pending entry.
  static Future<void> reject(String id, {String reason = ''}) async {
    await ApiClient.patch('/driver-sales', {'id': id, 'action': 'reject', 'reason': reason});
  }

  /// Accountant / admin: the delivery was billed (optionally record the bill no).
  /// For a payment-only entry, pass [accountId] (cash / bank account that received the
  /// money): the server then creates the receipt voucher in Receipts & Payments.
  /// Returns the server's stock warning (mortality could not be fully taken
  /// out of stock), or null.
  static Future<String?> markEntered(String id, {String billNo = '', String? accountId}) async {
    final res = await ApiClient.patch('/driver-sales', {
      'id': id,
      'action': 'enter',
      'billNo': billNo,
      if (accountId != null) 'accountId': accountId,
    });
    return res is Map ? res['stockWarning']?.toString() : null;
  }
}