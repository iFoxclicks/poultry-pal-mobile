import '../models/driver_cash_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';

class DriverCashService {
  /// Driver: own cash position for [date] (yyyy-MM-dd).
  static Future<DriverCashSummary> loadMine(String date) async {
    final res = await ApiClient.get('/driver-cash', queryParams: {'date': date});
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return DriverCashSummary.fromJson(
        m['summary'] is Map<String, dynamic> ? m['summary'] as Map<String, dynamic> : {});
  }

  /// Driver: report the cash counted in hand.
  static Future<void> handover(String date, double counted, String note) async {
    await ApiClient.post('/driver-cash',
        {'action': 'handover', 'date': date, 'countedCash': counted, 'note': note});
  }

  /// Admin / accountant: every driver's summary for [date].
  static Future<({List<DriverRef> drivers, List<DriverCashSummary> summaries})> loadAll(
      String date) async {
    final res = await ApiClient.get('/driver-cash', queryParams: {'date': date});
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return (
      drivers: listOf(m, 'drivers')
          .whereType<Map<String, dynamic>>()
          .map((d) => DriverRef(asString(d['id']), asString(d['name'])))
          .toList(),
      summaries: listOf(m, 'summaries')
          .whereType<Map<String, dynamic>>()
          .map(DriverCashSummary.fromJson)
          .toList(),
    );
  }

  /// Admin / accountant: record cash handed to a driver.
  static Future<void> give(String employeeId, String date, double amount, String note) async {
    await ApiClient.post('/driver-cash', {
      'action': 'give',
      'employeeId': employeeId,
      'date': date,
      'amount': amount,
      'note': note,
    });
  }

  /// Admin / accountant: accept the driver's handover.
  /// Returns the amount the server put back into the Cash account.
  static Future<double> confirm(String employeeId, String date) async {
    final res = await ApiClient.patch(
        '/driver-cash', {'action': 'confirm', 'employeeId': employeeId, 'date': date});
    return res is Map ? asDouble(res['returnedToAccount']) : 0;
  }
}
