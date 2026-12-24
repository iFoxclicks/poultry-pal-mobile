import 'package:flutter/foundation.dart';
import '../models/models.dart';
import 'auth_service.dart';
import 'draft_queue.dart';
import 'offline_queue.dart';
import 'push_notification_service.dart';

class AuthProvider extends ChangeNotifier {
  AppUser? _user;
  bool _loading = true;

  AppUser? get user => _user;
  bool get loading => _loading;
  bool get isLoggedIn => _user != null;

  Future<void> restoreSession() async {
    _loading = true;
    notifyListeners();
    _user = await AuthService.tryRestoreSession();
    DraftQueue.setOwner(_user?.id);
    OfflineQueue.setOwner(_user?.id);
    _loading = false;
    notifyListeners();
  }

  Future<void> login(String username, String password, String role) async {
    _user = await AuthService.login(username, password, role);
    DraftQueue.setOwner(_user?.id);
    OfflineQueue.setOwner(_user?.id);
    notifyListeners();
  }

  Future<void> signupCustomer(String name, String password) async {
    _user = await AuthService.signupCustomer(name, password);
    DraftQueue.setOwner(_user?.id);
    OfflineQueue.setOwner(_user?.id);
    notifyListeners();
  }

  Future<void> logout() async {
    // Clear local app state first and unconditionally — the user should
    // never be stuck "logged in" in the UI just because clearing the
    // stored token failed or hung underneath us.
    _user = null;
    DraftQueue.setOwner(null);
    OfflineQueue.setOwner(null);
    notifyListeners();
    try {
      // Stop this device receiving the logged-out user's notifications.
      // Must run before the token is cleared below.
      await PushNotificationService.unregister().timeout(const Duration(seconds: 3));
    } catch (_) {}
    try {
      await AuthService.logout().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Token clearing is best-effort at this point; the UI has already
      // moved on. See ApiClient's storage layer for why this can fail.
    }
  }
}