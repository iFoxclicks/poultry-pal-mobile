import '../models/rate_models.dart';
import '../models/wholesale_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';
import 'draft_queue.dart';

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

  /// Every rate saved in [month] (yyyy-MM), for the calendar view.
  static Future<RateCalendar> getCalendar(String month, {String? type}) async {
    final res = await ApiClient.get('/rate', queryParams: {
      'view': 'calendar',
      'month': month,
      if (type != null) 'type': type,
    });
    return RateCalendar.fromJson(
        res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Saves only the given entries: [{stockId, rate, unit: 'kg'|'piece'}].
  static Future<RateSaveResult> save(String date, List<Map<String, dynamic>> entries) async {
    final r = await DraftQueue.post(
      form: 'Rates',
      summary: '$date · ${entries.length} item${entries.length == 1 ? '' : 's'}',
      path: '/rate',
      body: {'date': date, 'entries': entries},
    );
    if (r.queued) return RateSaveResult(date: date, changes: const [], queued: true);
    final res = r.data;
    final changes = listOf(res, 'changes')
        .whereType<Map>()
        .map((e) => RateChange.fromJson(e.cast<String, dynamic>()))
        .toList();
    return RateSaveResult(date: date, changes: changes);
  }
}