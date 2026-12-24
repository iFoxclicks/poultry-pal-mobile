import '../models/driver_purchase_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';
import 'offline_store.dart';

/// Purchases entered by a Driver on the phone. They are only DRAFTS until the
/// wholesale accountant verifies them — nothing reaches stock or accounts here.
class DriverPurchaseService {
  /// Driver: own entries (+ dropdown options).
  static Future<DriverPurchaseList> loadMine() async {
    try {
      final res = await ApiClient.get('/driver-purchases');
      await OfflineStore.write('cache_driver_purchases', res);
      return DriverPurchaseList.fromJson(res);
    } catch (e) {
      // A real server refusal is passed on; a timeout still uses the cache.
      if (e is ApiException && !e.temporary) rethrow;
      // No network: reuse the last list + dropdown options so the form still opens.
      final cached = await OfflineStore.read('cache_driver_purchases');
      if (cached == null) rethrow;
      return DriverPurchaseList.fromJson(cached);
    }
  }

  /// Driver: submit a new entry for verification.
  static Future<String> submit(Map<String, dynamic> body, {String? key}) async {
    final res = await ApiClient.post('/driver-purchases', body, idempotencyKey: key);
    return res is Map ? (res['id'] ?? '').toString() : '';
  }

  /// Driver: withdraw an entry that is still pending.
  static Future<void> cancel(String id) async {
    await ApiClient.patch('/driver-purchases', {'id': id, 'action': 'cancel'});
  }

  /// Driver: edit an entry that is still pending.
  static Future<void> update(String id, Map<String, dynamic> entry) async {
    await ApiClient.patch('/driver-purchases', {'id': id, 'action': 'update', 'entry': entry});
  }

  /// Driver: delete an entry that is still pending.
  static Future<void> delete(String id) async {
    await ApiClient.patch('/driver-purchases', {'id': id, 'action': 'delete'});
  }

  /// Accountant / admin: all entries (pass status 'pending' for the to-do list).
  static Future<List<DriverDraft>> loadForReview({String? status}) async {
    final res = await ApiClient.get('/driver-purchases', queryParams: {
      if (status != null) 'status': status,
    });
    return listOf(res, 'drafts')
        .whereType<Map<String, dynamic>>()
        .map(DriverDraft.fromJson)
        .toList();
  }

  /// Retail cashier / admin: the load has really arrived (with what was received).
  static Future<void> confirmReceived(String id,
      {double birds = 0, double kg = 0, String note = ''}) async {
    await ApiClient.patch('/driver-purchases', {
      'id': id,
      'action': 'receive',
      'receivedBirds': birds,
      'receivedKg': kg,
      'note': note,
    });
  }

  /// Accountant / admin: reject a pending entry.
  static Future<void> reject(String id, {String reason = ''}) async {
    await ApiClient.patch(
        '/driver-purchases', {'id': id, 'action': 'reject', 'reason': reason});
  }
}