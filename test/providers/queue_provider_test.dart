import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workshop6_waiting_queue/models/client.dart';
import 'package:workshop6_waiting_queue/models/queue_state.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';
import 'package:workshop6_waiting_queue/providers/connectivity_provider.dart';
import 'package:workshop6_waiting_queue/providers/queue_provider.dart';
import 'package:workshop6_waiting_queue/repositories/queue_repository.dart';
import 'package:workshop6_waiting_queue/services/local_queue_service.dart';
import 'package:workshop6_waiting_queue/services/sync_service.dart';

import '../helpers/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late LocalQueueService localService;

  setUp(() async {
    localService = await LocalQueueService.open(
      databaseFactory: createDatabaseFactoryFfi(),
      inMemory: true,
    );
  });

  tearDown(() async {
    await localService.close();
  });

  QueueProvider buildProvider({
    FakeRemoteClientRepository? remote,
    FakeGeolocationService? geolocation,
    int pageSize = 20,
    Duration retryInterval = const Duration(seconds: 15),
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) {
    final repository = QueueRepository(
      localService: localService,
      remoteRepository: remote,
    );
    final provider = QueueProvider(
      repository: repository,
      syncService: SyncService(repository),
      geolocationService: geolocation ?? FakeGeolocationService(),
      pageSize: pageSize,
      retryInterval: retryInterval,
      clock: clock,
      idGenerator: idGenerator,
    );
    addTearDown(provider.dispose);
    return provider;
  }

  test('starts in the initial state before initialization', () {
    final provider = buildProvider();

    expect(provider.state, QueueState.initial);
    expect(provider.isLoading, isTrue);
    expect(provider.clients, isEmpty);
  });

  test('loads local clients and becomes loaded', () async {
    await localService.insertClientLocally(buildClient());

    final provider = buildProvider();
    await provider.initialize();

    expect(provider.state, QueueState.loaded);
    expect(provider.clients, hasLength(1));
    expect(provider.clients.single.name, 'Alice');
    expect(provider.pendingCount, 1);
  });

  test('becomes empty when no registrations exist', () async {
    final provider = buildProvider();
    await provider.initialize();

    expect(provider.state, QueueState.empty);
    expect(provider.isEmpty, isTrue);
    expect(provider.clients, isEmpty);
  });

  test('stores optional geolocation without blocking registration', () async {
    final provider = buildProvider(
      geolocation: FakeGeolocationService(buildPosition()),
      idGenerator: () => 'new-client',
      clock: () => DateTime.utc(2026, 1, 1, 12),
    );
    await provider.initialize();

    await provider.addClient('Alice');

    final stored = await localService.getClients();
    final client = stored.single;

    expect(provider.state, QueueState.loaded);
    expect(client.id, 'new-client');
    expect(client.lat, 37.7749);
    expect(client.lng, -122.4194);
    expect(client.locationAccuracy, 10);
    expect(client.locationCapturedAt, isNotNull);
    expect(client.syncStatus, SyncStatus.pending);
  });

  test('registers even when geolocation is denied or unavailable', () async {
    final provider = buildProvider(
      geolocation: FakeGeolocationService(null),
      idGenerator: () => 'no-location',
    );
    await provider.initialize();

    await provider.addClient('Bob');

    final stored = await localService.getClients();

    expect(stored, hasLength(1));
    expect(stored.single.name, 'Bob');
    expect(stored.single.hasLocation, isFalse);
    expect(stored.single.locationCapturedAt, isNull);
  });

  test('paginates with page size 20 and loads the remainder', () async {
    for (var i = 0; i < 25; i++) {
      await localService.insertClientLocally(
        buildClient(
          id: 'client-$i',
          name: 'Client $i',
          createdAt: DateTime.utc(2026, 1, 1, 12).add(Duration(minutes: i)),
        ),
      );
    }

    final provider = buildProvider();
    await provider.initialize();

    expect(provider.clients, hasLength(20));
    expect(provider.hasMore, isTrue);

    await provider.loadMore();

    expect(provider.clients, hasLength(25));
    expect(provider.hasMore, isFalse);
    expect(provider.state, QueueState.loaded);
  });

  test('marks a registration synced after a successful upload', () async {
    final remote = FakeRemoteClientRepository();
    addTearDown(remote.close);
    final provider = buildProvider(
      remote: remote,
      idGenerator: () => 'sync-me',
    );
    await provider.initialize();

    await provider.addClient('Alice');
    await provider.syncCompletion;

    final stored = await localService.getClients();

    expect(remote.upserted, hasLength(1));
    expect(remote.upserted.single.id, 'sync-me');
    expect(stored.single.syncStatus, SyncStatus.synced);
    expect(provider.pendingCount, 0);
  });

  test('keeps local records and reports failures when sync fails', () async {
    final remote = FakeRemoteClientRepository(failingIds: {'failing'});
    addTearDown(remote.close);
    await localService.insertClientLocally(buildClient(id: 'failing'));

    final provider = buildProvider(remote: remote);
    await provider.initialize();
    await provider.syncCompletion;

    final stored = await localService.getClients();

    expect(stored, hasLength(1));
    expect(stored.single.syncStatus, SyncStatus.failed);
    expect(provider.clients, hasLength(1));
    expect(provider.pendingCount, 1);
    expect(provider.errorMessage, isNotNull);
  });

  test('merges realtime events without duplicate records', () async {
    final remote = FakeRemoteClientRepository();
    addTearDown(remote.close);
    final provider = buildProvider(remote: remote);
    await provider.initialize();

    final remoteClient = buildClient(
      id: 'remote-1',
      name: 'Remote Client',
      lat: 1.2345,
      lng: 6.789,
    );

    remote.controller.add(<Client>[remoteClient]);
    remote.controller.add(<Client>[remoteClient]);

    await waitUntil(() async {
      final stored = await localService.getClients();
      return provider.clients.where((client) => client.id == 'remote-1').length ==
              1 &&
          stored.where((client) => client.id == 'remote-1').length == 1;
    });

    final stored = await localService.getClients();

    expect(stored.where((client) => client.id == 'remote-1'), hasLength(1));
    expect(stored.single.syncStatus, SyncStatus.synced);
    expect(remote.upserted, isEmpty);
  });

  test(
    'keeps an offline registration pending and syncs it when connectivity returns',
    () async {
      final remote = FakeRemoteClientRepository();
      addTearDown(remote.close);
      final connectivityService = FakeConnectivityService(connected: false);
      final connectivity = ConnectivityProvider(
        connectivityService,
        debounceDuration: Duration.zero,
      );
      await connectivity.initialize();
      addTearDown(() async {
        connectivity.dispose();
        await connectivityService.close();
      });

      final repository = QueueRepository(
        localService: localService,
        remoteRepository: remote,
      );
      final provider = QueueProvider(
        repository: repository,
        syncService: SyncService(repository),
        geolocationService: FakeGeolocationService(),
        connectivityProvider: connectivity,
        retryInterval: const Duration(hours: 1),
        idGenerator: () => 'offline-client',
      );
      addTearDown(provider.dispose);

      await provider.initialize();
      expect(provider.state, QueueState.empty);
      expect(remote.upserted, isEmpty);

      await provider.addClient('Offline Alice');

      final beforeReconnect = await localService.getClients();
      expect(beforeReconnect.single.syncStatus, SyncStatus.pending);
      expect(provider.pendingCount, 1);
      expect(provider.clients.single.isSynced, isFalse);
      expect(remote.upserted, isEmpty);

      connectivityService.emit(true);
      await waitUntil(() async => remote.upserted.isNotEmpty);
      await provider.syncCompletion;

      final afterReconnect = await localService.getClients();
      expect(remote.upserted.single.id, 'offline-client');
      expect(afterReconnect.single.syncStatus, SyncStatus.synced);
      expect(provider.pendingCount, 0);
    },
  );
}
