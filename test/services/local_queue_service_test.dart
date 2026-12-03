import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workshop6_waiting_queue/models/client.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';
import 'package:workshop6_waiting_queue/services/local_queue_service.dart';

void main() {
  sqfliteFfiInit();

  late LocalQueueService service;

  setUp(() async {
    service = await LocalQueueService.open(
      databaseFactory: createDatabaseFactoryFfi(),
      inMemory: true,
    );
  });

  tearDown(() async {
    await service.close();
  });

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

  test('inserts a client with location and sync metadata', () async {
    await service.insertClientLocally(
      buildClient(lat: 37.7749, lng: -122.4194, locationAccuracy: 12),
    );

    final clients = await service.getClients();

    expect(clients, hasLength(1));
    expect(clients.single.id, 'client-1');
    expect(clients.single.name, 'Alice');
    expect(clients.single.lat, 37.7749);
    expect(clients.single.lng, -122.4194);
    expect(clients.single.locationAccuracy, 12);
    expect(clients.single.syncStatus, SyncStatus.pending);
  });

  test('returns only clients that still need a server copy', () async {
    await service.insertClientLocally(buildClient(id: 'pending'));
    await service.insertClientLocally(
      buildClient(id: 'syncing', syncStatus: SyncStatus.syncing),
    );
    await service.insertClientLocally(
      buildClient(id: 'failed', syncStatus: SyncStatus.failed),
    );
    await service.insertClientLocally(
      buildClient(id: 'synced', syncStatus: SyncStatus.synced),
    );

    final pending = await service.getPendingClients();
    final unsynced = await service.getUnsyncedClients();

    expect(pending.map((client) => client.id).toSet(), {
      'pending',
      'syncing',
      'failed',
    });
    expect(unsynced.map((client) => client.id).toSet(), pending
        .map((client) => client.id)
        .toSet());
  });

  test('updates sync status and records the last sync error', () async {
    await service.insertClientLocally(buildClient());

    await service.updateSyncStatus(
      'client-1',
      SyncStatus.failed,
      error: 'network down',
    );

    var clients = await service.getClients();
    expect(clients.single.syncStatus, SyncStatus.failed);
    expect(clients.single.lastSyncError, 'network down');

    await service.markClientAsSynced('client-1');

    clients = await service.getClients();
    expect(clients.single.syncStatus, SyncStatus.synced);
    expect(clients.single.lastSyncError, isNull);
  });

  test('paginates with the requested limit and offset', () async {
    for (var i = 0; i < 25; i++) {
      await service.insertClientLocally(
        buildClient(
          id: 'client-$i',
          name: 'Client $i',
          createdAt: DateTime.utc(2026, 1, 1, 12).add(Duration(minutes: i)),
        ),
      );
    }

    final firstPage = await service.getClientsPage(offset: 0, limit: 20);
    final secondPage = await service.getClientsPage(offset: 20, limit: 20);

    expect(firstPage, hasLength(20));
    expect(firstPage.first.id, 'client-0');
    expect(firstPage.last.id, 'client-19');
    expect(secondPage, hasLength(5));
    expect(secondPage.first.id, 'client-20');
    expect(secondPage.last.id, 'client-24');
    expect(await service.countClients(), 25);
  });

  test('replaces an existing local row with the same id', () async {
    await service.insertClientLocally(buildClient(name: 'Alice'));
    await service.insertClientLocally(buildClient(name: 'Alice Updated'));

    final clients = await service.getClients();

    expect(clients, hasLength(1));
    expect(clients.single.name, 'Alice Updated');
  });

  test('deletes only the requested client', () async {
    await service.insertClientLocally(buildClient(id: 'one'));
    await service.insertClientLocally(buildClient(id: 'two'));

    await service.deleteClient('one');

    final clients = await service.getClients();
    expect(clients, hasLength(1));
    expect(clients.single.id, 'two');
  });

  test('database instances are isolated from each other', () async {
    final otherService = await LocalQueueService.open(
      databaseFactory: createDatabaseFactoryFfi(),
      inMemory: true,
    );

    await service.insertClientLocally(buildClient());
    final otherClients = await otherService.getClients();

    expect(otherClients, isEmpty);

    await otherService.close();
  });
}
