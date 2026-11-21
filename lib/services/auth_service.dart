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

  /// First-time customer sign-up: the shop already added the customer in Party
  /// Master; the server matches the name, creates the login and signs them in.
  static Future<AppUser> signupCustomer(String name, String password) async {
    final res = await ApiClient.post(
      '/auth/login',
      {'action': 'customer_signup', 'name': name, 'password': password},
      auth: false,
    );
    if (res['success'] != true) {
      throw ApiException(res['error'] ?? 'Could not create the account');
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