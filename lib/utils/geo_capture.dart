import 'package:geolocator/geolocator.dart';

/// Best-effort GPS fix for a driver entry. Never blocks or throws: if location is off, denied or
/// slow (more than 10 s), returns null and the entry is simply saved without a location.
Future<Map<String, dynamic>?> captureGeo() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 10),
      ),
    );
    return {
      'lat': pos.latitude,
      'lng': pos.longitude,
      'accuracy': pos.accuracy,
      'mocked': pos.isMocked,
    };
  } catch (_) {
    return null;
  }
}
