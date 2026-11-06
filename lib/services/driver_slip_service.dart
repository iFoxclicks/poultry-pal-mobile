import 'dart:convert';
import 'dart:typed_data';

import '../utils/parsing.dart';
import 'api_client.dart';

/// Weight slip / scale photos on driver entries. kind: 'purchase' (at the farm) or 'sale' (at the customer).
class DriverSlipService {
  /// Driver: attach one JPEG to their own pending entry. Returns the slip ID.
  static Future<String> upload(String kind, String draftId, Uint8List jpeg,
      {String label = 'slip'}) async {
    final res = await ApiClient.post('/driver-slips', {
      'kind': kind,
      'draftId': draftId,
      'photo': base64Encode(jpeg),
      'label': label,
    });
    return res is Map ? asString(res['id']) : '';
  }

  /// Driver / accountant / admin: load one photo by slip id.
  static Future<Uint8List?> fetch(String slipId) async {
    final res = await ApiClient.get('/driver-slips', queryParams: {'id': slipId});
    final b64 = res is Map ? asString(res['photo']) : '';
    return b64.isEmpty ? null : base64Decode(b64);
  }
}
