import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_client.dart';
import '../main.dart' show rootScaffoldMessengerKey;

class PushNotificationService {
  static final _messaging = FirebaseMessaging.instance;

  /// Bumped every time a push arrives while the app is open, so screens that
  /// show a pending-count badge (driver entries) can refresh it straight away.
  static final ValueNotifier<int> messageTick = ValueNotifier<int>(0);

  // Firebase Console → Project settings → Cloud Messaging → Web Push
  // certificates → "Key pair". Required for getToken() to work on web;
  // without it, getToken() silently returns null on Chrome/web builds.
  static const String _webVapidKey = 'BEqbnHI9UFFAFDYXISacAb2C8u_BKLVYEXwCN5_51P-81-szm6DPbThU3EReaaH9Neuw_Jsoj1_KNYSg5g_AzrI';

  static const _prefKey = 'push_enabled';
  static bool _refreshListening = false;

  /// The user's own on/off choice for this device (Settings screen). Default: on.
  static Future<bool> isEnabledPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Settings switch. ON: asks permission if needed and registers this device.
  /// OFF: removes this device's registration on the server (no more alerts here) and
  /// hides in-app alert banners. The phone's own permission is not touched.
  static Future<void> setEnabled(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, on);
    if (on) {
      await initAndRegister();
    } else {
      await unregister();
    }
  }

  static String get _platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.android:
      default:
        return 'android';
    }
  }

  /// Requests permission, gets the device's FCM token, and registers it
  /// with the backend so server-side jobs (e.g. low-stock alerts) can
  /// target this device. Call once after login.
  static Future<void> initAndRegister() async {
    if (!await isEnabledPref()) return; // user turned notifications off in Settings
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    String? token;
    try {
      token = kIsWeb
          ? await _messaging.getToken(vapidKey: _webVapidKey)
          : await _messaging.getToken();
    } catch (e) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('PushNotificationService: getToken() failed: $e');
      }
      return;
    }

    if (token == null) {
      if (kDebugMode) {
        // ignore: avoid_print
        print('PushNotificationService: getToken() returned null');
      }
      return;
    }

    await _register(token);

    // Re-register if the token rotates (FCM tokens can change).
    if (!_refreshListening) {
      _refreshListening = true;
      _messaging.onTokenRefresh.listen((newToken) async {
        if (await isEnabledPref()) _register(newToken);
      });
    }
  }

  /// Shows an in-app banner for messages that arrive while the app is open
  /// and the tab/window is visible. Call once at startup, before login —
  /// this is independent of registration/tokens and just needs Firebase
  /// to be initialized.
  static void listenForegroundMessages() {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      messageTick.value++;
      if (!await isEnabledPref()) return; // switched off: no in-app banner
      final title = message.notification?.title ?? 'Notification';
      final body = message.notification?.body ?? '';
      final context = rootScaffoldMessengerKey.currentState;
      if (context == null) return;
      context.showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (body.isNotEmpty) Text(body),
            ],
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    });
  }

  /// Removes this device's registration for the current user. Call on logout,
  /// BEFORE the auth token is cleared (the request needs it), so the device
  /// stops receiving this user's notifications.
  static Future<void> unregister() async {
    try {
      final token = kIsWeb
          ? await _messaging.getToken(vapidKey: _webVapidKey)
          : await _messaging.getToken();
      if (token == null) return;
      await ApiClient.post('/notifications/unregister-device', {'fcmToken': token});
    } catch (_) {
      // Best-effort — the server also moves a token to whoever logs in next.
    }
  }

  static Future<void> _register(String token) async {
    try {
      await ApiClient.post('/notifications/register-device', {
        'fcmToken': token,
        'platform': _platformName,
      });
    } catch (e) {
      // Non-fatal — app still works without push notifications — but log
      // it so failures aren't invisible during development.
      if (kDebugMode) {
        // ignore: avoid_print
        print('PushNotificationService: register-device failed: $e');
      }
    }
  }
}