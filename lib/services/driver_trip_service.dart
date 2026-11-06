import '../models/driver_trip_models.dart';
import 'api_client.dart';

class DriverTripService {
  static Future<({TripTotals totals, List<DriverTrip> trips})> load(String from, String to) async {
    final res = await ApiClient.get('/driver-trips', queryParams: {'from': from, 'to': to});
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return (
      totals: TripTotals.fromJson(
          m['totals'] is Map<String, dynamic> ? m['totals'] as Map<String, dynamic> : {}),
      trips: (m['trips'] is List ? m['trips'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(DriverTrip.fromJson)
          .toList(),
    );
  }
}
