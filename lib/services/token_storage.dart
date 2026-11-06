// Picks the right token storage backend at compile time: secure OS storage
// on mobile/desktop, plain localStorage on web. See token_storage_web.dart
// for why web deliberately does not use flutter_secure_storage.
export 'token_storage_stub.dart'
    if (dart.library.io) 'token_storage_io.dart'
    if (dart.library.html) 'token_storage_web.dart';
