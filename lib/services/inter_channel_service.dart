import '../models/inter_channel_models.dart';
import '../utils/parsing.dart';
import 'api_client.dart';

class InterChannelService {
  /// Drafts for the logged-in desk (server scopes by role).
  static Future<List<InterChannelDraft>> getDrafts() async {
    final res = await ApiClient.get('/inter-channel-drafts');
    return listOf(res, 'drafts')
        .whereType<Map<String, dynamic>>()
        .map(InterChannelDraft.fromJson)
        .toList();
  }

  /// Returns the invoice number created on this side (if any).
  static Future<String?> accept(String id,
      {String? accountId, String? invoice}) async {
    final res = await ApiClient.patch('/inter-channel-drafts/$id', {
      'action': 'accept',
      if (accountId != null && accountId.isNotEmpty) 'accountId': accountId,
      if (invoice != null && invoice.trim().isNotEmpty) 'invoice': invoice.trim(),
    });
    return res is Map ? asStringOrNull(res['invoice']) : null;
  }

  static Future<void> reject(String id, {String? reason}) async {
    await ApiClient.patch('/inter-channel-drafts/$id', {
      'action': 'reject',
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
  }
}
    