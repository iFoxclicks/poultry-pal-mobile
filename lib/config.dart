class AppConfig {
  // IMPORTANT: change this to match your backend.
  //
  // - Android emulator reaching a server on your dev machine: use 10.0.2.2
  //   instead of localhost (10.0.2.2 is the emulator's alias for the host).
  // - Physical phone on the same WiFi as your dev machine: use your PC's
  //   LAN IP, e.g. http://192.168.1.5:8080 (find it with `ipconfig`).
  // - Production: your real domain, e.g. https://erp.jagadeeshpoultry.com
  // static const String apiBaseUrl = "http://localhost:8080/api/mobile";
  static const String apiBaseUrl = "https://poultry-pal.onrender.com/api/mobile";
  // Hosted demo (Render):
  // static const String apiBaseUrl = "https://poultry-pal.onrender.com/api/mobile"; 

  static const String appName = "jagadeesh Poultry";

  // Public website (same host as the API) used for the legal pages.
  static String get siteBaseUrl => apiBaseUrl.replaceFirst(RegExp(r'/api/mobile/?$'), '');
  static String get privacyPolicyUrl => '$siteBaseUrl/privacy-policy';
  static String get deleteAccountUrl => '$siteBaseUrl/delete-account';
} 

