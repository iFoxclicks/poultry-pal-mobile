import '../models/driver_loss_models.dart';
import 'api_client.dart';

class DriverLossService {
  /// Admin / wholesale accountant: mortality + shrinkage report for a date range.
  static Future<LossReport> load(String from, String to) async {
    final res = await ApiClient.get('/driver-trips',
        queryParams: {'from': from, 'to': to, 'view': 'losses'});
    return LossReport.fromJson(res);
  }

  /// Driver: dead birds on one of MY purchase entries (at the farm / on the way).
  static Future<void> setPurchaseDead(String id, double atFarm, double onTheWay) async {
    await ApiClient.patch('/driver-purchases', {
      'id': id,
      'action': 'mortality',
      'deadAtFarm': atFarm,
      'deadInTransit': onTheWay,
    });
  }
}
