import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:workshop6_waiting_queue/services/geolocation_service.dart';

class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  _FakeGeolocatorPlatform({
    this.serviceEnabled = true,
    this.permission = LocationPermission.whileInUse,
    this.requestResult = LocationPermission.whileInUse,
    this.position,
  });

  final bool serviceEnabled;
  final LocationPermission permission;
  final LocationPermission requestResult;
  final Position? position;

  int requestCount = 0;
  int positionCount = 0;
  LocationSettings? lastSettings;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return requestResult;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positionCount++;
    lastSettings = locationSettings;
    final result = position;
    if (result == null) {
      throw StateError('No location fix available');
    }
    return result;
  }
}

Position buildPosition() {
  return Position(
    latitude: 12.3456,
    longitude: -65.4321,
    timestamp: DateTime.utc(2026, 1, 1, 12),
    accuracy: 10,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

void main() {
  const service = GeolocationService();
  late GeolocatorPlatform originalInstance;

  setUp(() {
    originalInstance = GeolocatorPlatform.instance;
  });

  tearDown(() {
    GeolocatorPlatform.instance = originalInstance;
  });

  test('returns a position using low accuracy and a 10 second timeout', () async {
    final fake = _FakeGeolocatorPlatform(position: buildPosition());
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNotNull);
    expect(result!.latitude, 12.3456);
    expect(result.longitude, -65.4321);
    expect(fake.lastSettings?.accuracy, LocationAccuracy.low);
    expect(fake.lastSettings?.timeLimit, const Duration(seconds: 10));
  });

  test('returns null when location services are disabled', () async {
    final fake = _FakeGeolocatorPlatform(
      serviceEnabled: false,
      position: buildPosition(),
    );
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNull);
    expect(fake.requestCount, 0);
    expect(fake.positionCount, 0);
  });

  test('requests permission when denied and succeeds when granted', () async {
    final fake = _FakeGeolocatorPlatform(
      permission: LocationPermission.denied,
      requestResult: LocationPermission.whileInUse,
      position: buildPosition(),
    );
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNotNull);
    expect(fake.requestCount, 1);
    expect(fake.positionCount, 1);
  });

  test('returns null when the permission request is denied', () async {
    final fake = _FakeGeolocatorPlatform(
      permission: LocationPermission.denied,
      requestResult: LocationPermission.denied,
      position: buildPosition(),
    );
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNull);
    expect(fake.requestCount, 1);
    expect(fake.positionCount, 0);
  });

  test('returns null without requesting when permission is deniedForever', () async {
    final fake = _FakeGeolocatorPlatform(
      permission: LocationPermission.deniedForever,
      position: buildPosition(),
    );
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNull);
    expect(fake.requestCount, 0);
    expect(fake.positionCount, 0);
  });

  test('returns null when the position is unavailable', () async {
    final fake = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fake;

    final result = await service.getCurrentPosition();

    expect(result, isNull);
    expect(fake.positionCount, 1);
  });
}
