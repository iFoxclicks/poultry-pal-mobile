import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config.dart';
import 'token_storage.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  /// True for a timeout or an unreadable reply: safe to try again later.
  final bool temporary;
  ApiException(this.message, [this.statusCode, this.temporary = false]);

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

  static const _readTimeout = Duration(seconds: 45);
  static const _writeTimeout = Duration(seconds: 90);

  static Future<http.Response> _limit(Future<http.Response> req, Duration limit) =>
      req.timeout(limit,
          onTimeout: () => throw ApiException(
              'The server took too long to respond. Check before trying again.',
              408,
              true));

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
    final res = await _limit(
        http.get(uri, headers: await _headers(auth: auth)), _readTimeout);
    return _handle(res);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> body,
      {bool auth = true, Duration? timeout, String? idempotencyKey}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    var req = http.post(
      uri,
      headers: {
        ...await _headers(auth: auth),
        if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
      },
      body: jsonEncode(body),
    );
    // Used by the draft queue so a dead connection fails fast instead of hanging.
    return _handle(timeout != null
        ? await req.timeout(timeout)
        : await _limit(req, _writeTimeout));
  }

  static Future<dynamic> patch(String path, Map<String, dynamic> body,
      {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _limit(
        http.patch(uri,
            headers: await _headers(auth: auth), body: jsonEncode(body)),
        _writeTimeout);
    return _handle(res);
  }

  static Future<dynamic> put(String path, Map<String, dynamic> body,
      {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _limit(
        http.put(uri,
            headers: await _headers(auth: auth), body: jsonEncode(body)),
        _writeTimeout);
    return _handle(res);
  }

  static Future<dynamic> delete(String path, {bool auth = true}) async {
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path');
    final res = await _limit(
        http.delete(uri, headers: await _headers(auth: auth)), _writeTimeout);
    return _handle(res);
  }

  static dynamic _handle(http.Response res) {
    dynamic decoded;
    var unreadable = false;
    try {
      decoded = res.body.isNotEmpty ? jsonDecode(res.body) : null;
    } on FormatException {
      unreadable = true; // e.g. an HTML error page from a proxy
    }
    if (unreadable && res.statusCode >= 200 && res.statusCode < 300) {
      throw ApiException('Unexpected reply from the server. Please try again.', 503, true);
    }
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
    throw ApiException(message, res.statusCode, res.statusCode == 429 || (unreadable && res.statusCode >= 500));
  }
}