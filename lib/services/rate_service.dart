import '../models/rate_models.dart';
import '../models/wholesale_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';

class RateService {
  /// Items + saved rates for [date] (yyyy-MM-dd). [type] ('retail' or
  /// 'wholesale') only matters for admin; other roles are scoped server-side.
  static Future<RateSheet> getSheet(String date, {String? type}) async {
    final res = await ApiClient.get('/rate', queryParams: {
      'date': date,
      if (type != null) 'type': type,
    });
    return RateSheet.fromJson(res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Saves only the given entries: [{stockId, rate, unit: 'kg'|'piece'}].
  static Future<RateSaveResult> save(String date, List<Map<String, dynamic>> entries) async {
    final res = await ApiClient.post('/rate', {'date': date, 'entries': entries});
    final changes = listOf(res, 'changes')
        .whereType<Map>()
        .map((e) => RateChange.fromJson(e.cast<String, dynamic>()))
        .toList();
    return RateSaveResult(date: date, changes: changes);
  }
}
