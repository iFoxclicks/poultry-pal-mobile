// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

// flutter_secure_storage's web backend is explicitly documented as
// "experimental — use at your own risk" and has open reports of read/write/
// delete calls hanging or throwing on web. A browser has no OS keychain to
// back "secure" storage with anyway, so there's nothing lost by going
// straight to localStorage here: it's synchronous under the hood, can't
// hang the way the WebCrypto-based backend can, and is exactly as durable
// as flutter_secure_storage's own web storage (both ultimately sit in
// LocalStorage).

Future<void> platformWriteToken(String key, String value) async {
  html.window.localStorage[key] = value;
}

Future<String?> platformReadToken(String key) async {
  return html.window.localStorage[key];
}

Future<void> platformDeleteToken(String key) async {
  html.window.localStorage.remove(key);
}
