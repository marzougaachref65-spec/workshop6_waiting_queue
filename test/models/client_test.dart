import 'package:flutter_test/flutter_test.dart';
import 'package:workshop6_waiting_queue/models/client.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';

void main() {
  group('Client model', () {
    test('a client without a location reports hasLocation as false', () {
      final client = Client(
        id: '1',
        name: 'Test Client',
        createdAt: DateTime.utc(2026, 1, 1),
      );

      expect(client.hasLocation, isFalse);
      expect(client.lat, isNull);
      expect(client.lng, isNull);
    });

    test('a client with coordinates reports hasLocation as true', () {
      final client = Client(
        id: '1',
        name: 'Test Client',
        lat: 12.34,
        lng: -56.78,
        locationAccuracy: 10,
        createdAt: DateTime.utc(2026, 1, 1),
      );

      expect(client.hasLocation, isTrue);
    });

    test('remote payload excludes local synchronization metadata', () {
      final client = Client(
        id: '1',
        name: 'Test Client',
        lat: 12.34,
        lng: -56.78,
        locationAccuracy: 10,
        locationCapturedAt: DateTime.utc(2026, 1, 1, 12),
        createdAt: DateTime.utc(2026, 1, 1),
        syncStatus: SyncStatus.failed,
        lastSyncError: 'boom',
      );

      final payload = client.toRemoteMap();

      expect(payload.containsKey('sync_status'), isFalse);
      expect(payload.containsKey('last_sync_error'), isFalse);
      expect(payload['location_accuracy_m'], 10);
      expect(payload['location_captured_at'], isNotNull);
      expect(payload['lat'], 12.34);
    });

    test('local payload keeps synchronization metadata', () {
      final client = Client(
        id: '1',
        name: 'Test Client',
        createdAt: DateTime.utc(2026, 1, 1),
        syncStatus: SyncStatus.failed,
        lastSyncError: 'boom',
      );

      final payload = client.toLocalMap();

      expect(payload['sync_status'], 'failed');
      expect(payload['last_sync_error'], 'boom');
    });

    test('fromSupabaseMap always produces a synced client', () {
      final client = Client.fromSupabaseMap({
        'id': 'remote-1',
        'name': 'Remote',
        'lat': 1.5,
        'lng': 2.5,
        'location_accuracy_m': 8,
        'location_captured_at': '2026-01-01T12:00:00.000Z',
        'created_at': '2026-01-01T12:00:00.000Z',
      });

      expect(client.isSynced, isTrue);
      expect(client.syncStatus, SyncStatus.synced);
      expect(client.locationAccuracy, 8);
    });

    test('fromLocalMap reads the stored sync status', () {
      final client = Client.fromLocalMap({
        'id': 'local-1',
        'name': 'Local',
        'created_at': '2026-01-01T12:00:00.000Z',
        'sync_status': 'failed',
        'last_sync_error': 'offline',
      });

      expect(client.syncStatus, SyncStatus.failed);
      expect(client.lastSyncError, 'offline');
    });
  });
}
