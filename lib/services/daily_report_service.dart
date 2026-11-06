import '../models/daily_report.dart';
import 'api_client.dart';

class DailyReportService {
  /// [from] / [to] are inclusive calendar days. [scope] is 'retail' |
  /// 'wholesale' | null (= everything); the server only honours it for admins.
  static Future<DailyReport> get({
    required DateTime from,
    required DateTime to,
    String? scope,
  }) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final res = await ApiClient.get('/reports/daily', queryParams: {
      'from': iso(from),
      'to': iso(to),
      if (scope != null && scope != 'all') 'scope': scope,
    });
    return DailyReport.fromJson(Map<String, dynamic>.from(res as Map));
  }
}