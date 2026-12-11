import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config.dart';
import 'token_storage.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, [this.statusCode]);

  @override
  String toString() => message;
}

class ApiClient {
  static const _tokenKey = 'auth_token';

  // A storage call should be near-instant; this timeout is a backstop so a
  // misbehaving backend (native or web) can never hang the app — it just
  // means the app proceeds as if that operation failed, which callers
  // already handle.
  static const _storageTimeout = Duration(seconds: 4);

  /// Called when the server rejects a saved token (expired, or the user was
  /// switched off, deleted or given another role).
  static void Function()? onUnauthorized;

  static Future<void> saveToken(String token) async {
    try {
      await platformWriteToken(_tokenKey, token).timeout(_storageTimeout);
    } catch (_) {
      // Best-effort: if this fails the user will simply be asked to log
      // in again next launch, which is a reasonable fallback.
    }
  }

  static Future<String?> getToken() async {
    try {
      return await platformReadToken(_tokenKey).timeout(_storageTimeout);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearToken() async {
    // Best-effort and time-boxed: logging out must never get stuck behind
    // storage, whatever platform it runs on.
    try {
      await platformDeleteToken(_tokenKey).timeout(_storageTimeout);
    } catch (_) {
      // Ignored — see comment above.
    }
  }

  static Future<Map<String, String>> _headers({bool auth = true}) async {
    final headers = {'Content-Type': 'application/json'};
    if (auth) {
      final token = await getToken();
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  static Future<dynamic> get(
    String path, {
    bool auth = true,
    Map<String, String>? queryParams,
  }) async {
    var uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    if (queryParams != null && queryParams.isNotEmpty) {
      uri = uri.replace(queryParameters: {
        ...uri.queryParameters,
        ...queryParams,
      });
    }
    final res = await http.get(uri, headers: await _headers(auth: auth));
    return _handle(res);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> body,
      {bool auth = true, Duration? timeout}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    var req = http.post(
      uri,
      headers: await _headers(auth: auth),
      body: jsonEncode(body),
    );
    // Used by the draft queue so a dead connection fails fast instead of hanging.
    if (timeout != null) req = req.timeout(timeout);
    return _handle(await req);
  }

  static Future<dynamic> patch(String path, Map<String, dynamic> body,
      {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await http.patch(
      uri,
      headers: await _headers(auth: auth),
      body: jsonEncode(body),
    );
    return _handle(res);
  }

  static Future<dynamic> put(String path, Map<String, dynamic> body,
      {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await http.put(
      uri,
      headers: await _headers(auth: auth),
      body: jsonEncode(body),
    );
    return _handle(res);
  }

  static Future<dynamic> delete(String path, {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await http.delete(uri, headers: await _headers(auth: auth));
    return _handle(res);
  }

  static dynamic _handle(http.Response res) {
    final decoded = res.body.isNotEmpty ? jsonDecode(res.body) : null;
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return decoded;
    }
    if (res.statusCode == 401 &&
        (res.request?.headers.containsKey('Authorization') ?? false)) {
      onUnauthorized?.call();
    }
    final message = (decoded is Map && decoded['error'] != null)
        ? decoded['error'].toString()
        : 'Request failed (${res.statusCode})';
    throw ApiException(message, res.statusCode);
  }
}