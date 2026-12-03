import 'package:geolocator/geolocator.dart';

/// Optional, informational device location.
///
/// Registration must never be blocked by a missing GPS fix or denied
/// permission, so this service returns `null` instead of throwing.
class GeolocationService {
  const GeolocationService();

  static const Duration _timeout = Duration(seconds: 10);

  Future<Position?> getCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: _timeout,
        ),
      ).timeout(_timeout);
    } catch (_) {
      return null;
    }
  }
}
