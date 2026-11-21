import '../models/group_master_models.dart';
import 'api_client.dart';

/// Group Master API (same data as the web /group-master page).
class GroupMasterService {
  static Future<GroupMasterData> load() async {
    final res = await ApiClient.get('/group-master');
    return GroupMasterData.fromJson(
        res is Map<String, dynamic> ? res : <String, dynamic>{});
  }

  /// Adds an item, or edits it when [id] is given.
  static Future<void> save({
    String? id,
    required String party,
    required String slot,
    required String itemName,
    String itemCode = '',
    required String unit,
    required String stockType,
    required double conversionPercent,
    required double rate,
  }) async {
    final body = <String, dynamic>{
      if (id != null) 'id': id,
      'party': party,
      'slot': slot,
      'itemName': itemName,
      'itemCode': itemCode,
      'unit': unit,
      'stockType': stockType,
      'conversionPercent': conversionPercent,
      'rate': rate,
    };
    if (id == null) {
      await ApiClient.post('/group-master', body);
    } else {
      await ApiClient.patch('/group-master', body);
    }
  }

  static Future<void> delete(String id) async {
    await ApiClient.delete('/group-master?id=${Uri.encodeQueryComponent(id)}');
  }
}