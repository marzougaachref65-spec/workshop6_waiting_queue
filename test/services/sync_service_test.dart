import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workshop6_waiting_queue/models/client.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';
import 'package:workshop6_waiting_queue/repositories/queue_repository.dart';
import 'package:workshop6_waiting_queue/services/local_queue_service.dart';
import 'package:workshop6_waiting_queue/services/sync_service.dart';

import '../helpers/fakes.dart';

class _FlakyRemote extends FakeRemoteClientRepository {
  _FlakyRemote() : super();

  int attempts = 0;

  @override
  Future<void> upsertClient(Client client) async {
    attempts++;
    if (attempts == 1) {
      throw Exception('Network unavailable');
    }
    upserted.add(client);
  }
}

void main() {
  sqfliteFfiInit();

  late LocalQueueService localService;
  late QueueRepository repository;

  setUp(() async {
    localService = await LocalQueueService.open(
      databaseFactory: createDatabaseFactoryFfi(),
      inMemory: true,
    );
  });

  tearDown(() async {
    await localService.close();
  });

  test('synchronizes pending records and marks them synced', () async {
    final remote = FakeRemoteClientRepository();
    repository = QueueRepository(
      localService: localService,
      remoteRepository: remote,
    );
    final service = SyncService(repository);

    await localService.insertClientLocally(buildClient(id: 'one'));
    await localService.insertClientLocally(buildClient(id: 'two', name: 'Bob'));

    final result = await service.synchronize();

    expect(result.synced, 2);
    expect(result.failed, 0);
    expect(remote.upserted.map((client) => client.id), ['one', 'two']);
    expect(
      remote.upserted.first.toRemoteMap().containsKey('sync_status'),
      isFalse,
    );

    final stored = await localService.getClients();
    expect(stored.every((client) => client.isSynced), isTrue);
    expect(await localService.getPendingClients(), isEmpty);
  });

  test('one failed record does not block the remaining records', () async {
    final remote = FakeRemoteClientRepository(failingIds: {'failing'});
    repository = QueueRepository(
      localService: localService,
      remoteRepository: remote,
    );
    final service = SyncService(repository);

    await localService.insertClientLocally(buildClient(id: 'failing'));
    await localService.insertClientLocally(buildClient(id: 'working'));

    final result = await service.synchronize();

    expect(result.synced, 1);
    expect(result.failed, 1);
    expect(remote.upserted.map((client) => client.id), ['working']);

    final stored = await localService.getClients();
    final statuses = {
      for (final client in stored) client.id: client.syncStatus,
    };
    expect(statuses['failing'], SyncStatus.failed);
    expect(statuses['working'], SyncStatus.synced);
  });

  test('retries a failed record on a later synchronization', () async {
    final remote = _FlakyRemote();
    repository = QueueRepository(
      localService: localService,
      remoteRepository: remote,
    );
    final service = SyncService(repository);

    await localService.insertClientLocally(buildClient(id: 'retry'));

    final first = await service.synchronize();
    expect(first.failed, 1);
    expect(await localService.getPendingClients(), hasLength(1));

    final second = await service.synchronize();
    expect(second.synced, 1);

    final stored = await localService.getClients();
    expect(stored.single.isSynced, isTrue);
    expect(remote.upserted, hasLength(1));
    expect(remote.attempts, 2);
  });

  test('does not upload synced rows again', () async {
    final remote = FakeRemoteClientRepository();
    repository = QueueRepository(
      localService: localService,
      remoteRepository: remote,
    );
    final service = SyncService(repository);

    await localService.insertClientLocally(
      buildClient(syncStatus: SyncStatus.synced),
    );

    final result = await service.synchronize();

    expect(result.synced, 0);
    expect(remote.upserted, isEmpty);
  });

  test('reports remote unavailability without touching local rows', () async {
    repository = QueueRepository(localService: localService);
    final service = SyncService(repository);

    await localService.insertClientLocally(buildClient());

    final result = await service.synchronize();

    expect(result.remoteUnavailable, isTrue);
    expect(await localService.getPendingClients(), hasLength(1));
  });
}
