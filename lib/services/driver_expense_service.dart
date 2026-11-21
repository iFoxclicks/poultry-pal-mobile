import 'dart:convert';
import 'dart:typed_data';
import '../models/driver_expense_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';
import 'draft_queue.dart';

/// Trip expenses entered by a Driver on the phone. They are only DRAFTS until the
/// wholesale accountant adds them to a purchase — nothing reaches expenditure or
/// accounts here.
class DriverExpenseService {
  /// Driver: own expenses (+ dropdown options).
  static Future<DriverExpenseList> loadMine() async {
    final res = await ApiClient.get('/driver-expenses');
    return DriverExpenseList.fromJson(res);
  }

  /// One receipt photo of an expense (driver: own; accountant / admin: any).
  static Future<Uint8List> loadReceipt(String expenseId, {String? receiptId}) async {
    final res = await ApiClient.get('/driver-expenses', queryParams: {
      'receipt': expenseId,
      if (receiptId != null) 'rid': receiptId,
    });
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return base64Decode(asString(m['photo']));
  }

  /// Driver: report a new expense for the accountant.
  /// Returns true when there was no internet and the expense was kept as a draft.
  static Future<bool> submit(Map<String, dynamic> body) async {
    final r = await DraftQueue.post(
      form: 'Driver expense',
      summary: '${body['head'] ?? ''} · ₹${body['amount'] ?? ''}',
      path: '/driver-expenses',
      body: body,
    );
    return r.queued;
  }

  /// Driver: withdraw an expense that is still pending.
  static Future<void> cancel(String id) async {
    await ApiClient.patch('/driver-expenses', {'id': id, 'action': 'cancel'});
  }

  /// Driver: edit an entry that is still pending.
  static Future<void> update(String id, Map<String, dynamic> entry) async {
    await ApiClient.patch('/driver-expenses', {'id': id, 'action': 'update', 'entry': entry});
  }

  /// Driver: delete an entry that is still pending.
  static Future<void> delete(String id) async {
    await ApiClient.patch('/driver-expenses', {'id': id, 'action': 'delete'});
  }

  /// Accountant / admin: all expenses (pass status 'pending' for the to-do list).
  static Future<List<DriverExpense>> loadForReview({String? status}) async {
    final res = await ApiClient.get('/driver-expenses', queryParams: {
      if (status != null) 'status': status,
    });
    return listOf(res, 'expenses')
        .whereType<Map<String, dynamic>>()
        .map(DriverExpense.fromJson)
        .toList();
  }

  /// Accountant / admin: the expense was saved as a wholesale expenditure entry
  /// -> close it and link it to that entry.
  static Future<void> markAdded(String id,
      {required String resultId, String billNo = ''}) async {
    await ApiClient.patch('/driver-expenses', {
      'id': id,
      'action': 'added',
      'resultId': resultId,
      'billNo': billNo,
    });
  }

  /// Accountant / admin: reject a pending expense.
  static Future<void> reject(String id, {String reason = ''}) async {
    await ApiClient.patch(
        '/driver-expenses', {'id': id, 'action': 'reject', 'reason': reason});
  }
}