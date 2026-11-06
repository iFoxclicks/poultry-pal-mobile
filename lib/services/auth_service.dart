import '../models/models.dart';
import 'api_client.dart';

class AuthService {
  static Future<AppUser> login(
      String username, String password, String role) async {
    final res = await ApiClient.post(
      '/auth/login',
      {'username': username, 'password': password, 'role': role},
      auth: false,
    );
    if (res['success'] != true) {
      throw ApiException(res['error'] ?? 'Login failed');
    }
    await ApiClient.saveToken(res['token']);
    return AppUser.fromJson(res['user']);
  }

  static Future<AppUser?> tryRestoreSession() async {
    final token = await ApiClient.getToken();
    if (token == null) return null;
    try {
      final res = await ApiClient.get('/auth/me');
      return AppUser.fromJson(res['user']);
    } catch (_) {
      await ApiClient.clearToken();
      return null;
    }
  }

  static Future<void> logout() async {
    await ApiClient.clearToken();
  }
}
