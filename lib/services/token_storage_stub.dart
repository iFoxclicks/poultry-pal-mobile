// Fallback implementation — should never actually run in the app; it only
// exists so the conditional export in token_storage.dart always resolves
// to *something* on platforms/tools that define neither dart:io nor
// dart:html (e.g. certain analyzer/test contexts).

Future<void> platformWriteToken(String key, String value) async {
  throw UnsupportedError('No token storage implementation for this platform.');
}

Future<String?> platformReadToken(String key) async => null;

Future<void> platformDeleteToken(String key) async {}
