import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:workshop6_waiting_queue/models/client.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';
import 'package:workshop6_waiting_queue/services/connectivity_service.dart';
import 'package:workshop6_waiting_queue/services/geolocation_service.dart';
import 'package:workshop6_waiting_queue/services/local_queue_service.dart';
import 'package:workshop6_waiting_queue/services/remote_client_repository.dart';

class InMemoryLocalQueueDataSource implements LocalQueueDataSource {
  final List<Client> _clients = <Client>[];

  @override
  Future<void> insertClientLocally(Client client) async {
    _clients.removeWhere((existing) => existing.id == client.id);
    _clients.add(client);
    _sort();
  }

  @override
  Future<List<Client>> getClients() async => List<Client>.of(_clients);

  @override
  Future<List<Client>> getClientsPage({
    required int offset,
    required int limit,
  }) async {
    _sort();
    if (offset >= _clients.length) {
      return const <Client>[];
    }
    final end = (offset + limit).clamp(0, _clients.length);
    return _clients.sublist(offset, end);
  }

  @override
  Future<List<Client>> getPendingClients() async => _clients
      .where((client) => client.syncStatus != SyncStatus.synced)
      .toList(growable: false);

  @override
  Future<List<Client>> getUnsyncedClients() => getPendingClients();

  @override
  Future<void> updateSyncStatus(
    String id,
    SyncStatus status, {
    String? error,
  }) async {
    final index = _clients.indexWhere((client) => client.id == id);
    if (index == -1) {
      return;
    }
    _clients[index] = _clients[index].copyWith(
      syncStatus: status,
      lastSyncError: error,
      clearLastSyncError: error == null,
    );
  }

  @override
  Future<void> markClientAsSynced(String id) =>
      updateSyncStatus(id, SyncStatus.synced);

  @override
  Future<int> countClients() async => _clients.length;

  @override
  Future<void> deleteClient(String id) async {
    _clients.removeWhere((client) => client.id == id);
  }

  @override
  Future<void> close() async {}

  void _sort() {
    _clients.sort((a, b) {
      final byDate = a.createdAt.compareTo(b.createdAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
  }
}

class ThrowingLocalQueueDataSource implements LocalQueueDataSource {
  @override
  Future<List<Client>> getClientsPage({
    required int offset,
    required int limit,
  }) async {
    throw Exception('database unavailable');
  }

  @override
  Future<List<Client>> getClients() async => const <Client>[];

  @override
  Future<List<Client>> getPendingClients() async => const <Client>[];

  @override
  Future<List<Client>> getUnsyncedClients() async => const <Client>[];

  @override
  Future<int> countClients() async => 0;

  @override
  Future<void> insertClientLocally(Client client) async {}

  @override
  Future<void> updateSyncStatus(
    String id,
    SyncStatus status, {
    String? error,
  }) async {}

  @override
  Future<void> markClientAsSynced(String id) async {}

  @override
  Future<void> deleteClient(String id) async {}

  @override
  Future<void> close() async {}
}

class FakeRemoteClientRepository implements RemoteClientRepository {
  FakeRemoteClientRepository({this.failingIds = const <String>{}});

  final Set<String> failingIds;
  final List<Client> upserted = <Client>[];
  final List<String> deleted = <String>[];
  final StreamController<List<Client>> controller =
      StreamController<List<Client>>.broadcast();

  List<Client> page = const <Client>[];

  @override
  Future<void> upsertClient(Client client) async {
    if (failingIds.contains(client.id)) {
      throw Exception('Network unavailable');
    }
    upserted.add(client);
  }

  @override
  Future<void> deleteClient(String id) async {
    deleted.add(id);
  }

  @override
  Future<List<Client>> fetchPage({
    required int offset,
    required int limit,
  }) async {
    if (offset >= page.length) {
      return const <Client>[];
    }
    final end = (offset + limit).clamp(0, page.length);
    return page.sublist(offset, end);
  }

  @override
  Stream<List<Client>> watchClients() => controller.stream;

  Future<void> close() => controller.close();
}

class FakeGeolocationService extends GeolocationService {
  FakeGeolocationService([this.position]);

  final Position? position;

  @override
  Future<Position?> getCurrentPosition() async => position;
}

class FakeConnectivityService implements ConnectivityService {
  FakeConnectivityService({
    this.connected = true,
    this.backendReachable = true,
  });

  final StreamController<bool> controller =
      StreamController<bool>.broadcast();

  bool connected;
  bool backendReachable;

  @override
  Stream<bool> get networkChanges => controller.stream;

  @override
  Future<bool> hasNetwork() async => connected;

  @override
  Future<bool> isBackendReachable() async => backendReachable;

  void emit(bool value) {
    connected = value;
    controller.add(value);
  }

  Future<void> close() => controller.close();
}

Future<void> waitUntil(FutureOr<bool> Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TestFailure('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class TestFailure implements Exception {
  TestFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

Position buildPosition({
  double latitude = 37.7749,
  double longitude = -122.4194,
  double accuracy = 10,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: DateTime.utc(2026, 1, 1, 12),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

Client buildClient({
  String id = 'client-1',
  String name = 'Alice',
  double? lat,
  double? lng,
  double? locationAccuracy,
  DateTime? createdAt,
  SyncStatus syncStatus = SyncStatus.pending,
}) {
  return Client(
    id: id,
    name: name,
    lat: lat,
    lng: lng,
    locationAccuracy: locationAccuracy,
    locationCapturedAt: lat == null ? null : DateTime.utc(2026, 1, 1, 12),
    createdAt: createdAt ?? DateTime.utc(2026, 1, 1, 12),
    syncStatus: syncStatus,
  );
}
