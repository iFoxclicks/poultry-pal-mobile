import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Android/iOS/macOS/Windows/Linux: flutter_secure_storage's native backends
// (Keychain, Keystore, DPAPI, libsecret) are solid here — this is exactly
// what the package is built for.
const _storage = FlutterSecureStorage();

Future<void> platformWriteToken(String key, String value) =>
    _storage.write(key: key, value: value);

Future<String?> platformReadToken(String key) => _storage.read(key: key);

Future<void> platformDeleteToken(String key) => _storage.delete(key: key);
