import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:workshop6_waiting_queue/models/sync_status.dart';
import 'package:workshop6_waiting_queue/providers/connectivity_provider.dart';
import 'package:workshop6_waiting_queue/providers/queue_provider.dart';
import 'package:workshop6_waiting_queue/repositories/queue_repository.dart';
import 'package:workshop6_waiting_queue/screens/queue_screen.dart';
import 'package:workshop6_waiting_queue/services/local_queue_service.dart';
import 'package:workshop6_waiting_queue/services/sync_service.dart';

import '../helpers/fakes.dart';

void main() {
  Future<({
    QueueProvider queue,
    ConnectivityProvider connectivity,
  })> pumpScreen(
    WidgetTester tester, {
    required LocalQueueDataSource local,
    FakeGeolocationService? geolocation,
    String Function()? idGenerator,
    DateTime Function()? clock,
  }) async {
    final connectivityService = FakeConnectivityService();
    final connectivity = ConnectivityProvider(
      connectivityService,
      debounceDuration: Duration.zero,
    );
    await connectivity.initialize();
    await connectivity.refresh();

    final repository = QueueRepository(localService: local);
    final queue = QueueProvider(
      repository: repository,
      syncService: SyncService(repository),
      geolocationService: geolocation ?? FakeGeolocationService(),
      connectivityProvider: connectivity,
      idGenerator: idGenerator,
      clock: clock,
    );
    await queue.initialize();

    addTearDown(() async {
      queue.dispose();
      connectivity.dispose();
      await connectivityService.close();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectivityProvider>.value(value: connectivity),
          ChangeNotifierProvider<QueueProvider>.value(value: queue),
        ],
        child: const MaterialApp(home: QueueScreen()),
      ),
    );
    await tester.pumpAndSettle();

    return (queue: queue, connectivity: connectivity);
  }

  testWidgets('shows the empty state when there are no registrations', (
    tester,
  ) async {
    await pumpScreen(tester, local: InMemoryLocalQueueDataSource());

    expect(find.text('Shared Waiting Queue'), findsOneWidget);
    expect(find.text('The waiting room is empty'), findsOneWidget);
  });

  testWidgets('shows a loading state before registrations are available', (
    tester,
  ) async {
    final local = InMemoryLocalQueueDataSource();
    final repository = QueueRepository(localService: local);
    final connectivityService = FakeConnectivityService(connected: false);
    final connectivity = ConnectivityProvider(
      connectivityService,
      debounceDuration: Duration.zero,
    );
    await connectivity.initialize();

    final queue = QueueProvider(
      repository: repository,
      syncService: SyncService(repository),
      geolocationService: FakeGeolocationService(),
      connectivityProvider: connectivity,
    );
    addTearDown(() async {
      queue.dispose();
      connectivity.dispose();
      await connectivityService.close();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectivityProvider>.value(value: connectivity),
          ChangeNotifierProvider<QueueProvider>.value(value: queue),
        ],
        child: const MaterialApp(home: QueueScreen()),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('loading-indicator')), findsOneWidget);
  });

  testWidgets('shows an error state when local storage fails', (tester) async {
    await pumpScreen(tester, local: ThrowingLocalQueueDataSource());

    expect(find.byKey(const Key('queue-error-state')), findsOneWidget);
    expect(find.text('Could not load the queue'), findsOneWidget);
    expect(find.byKey(const Key('queue-retry-button')), findsOneWidget);
  });

  testWidgets('does not expose precise coordinates to other clients', (
    tester,
  ) async {
    final local = InMemoryLocalQueueDataSource();
    await local.insertClientLocally(
      buildClient(lat: 37.7749, lng: -122.4194, locationAccuracy: 10),
    );

    await pumpScreen(tester, local: local);

    expect(find.text('Alice'), findsOneWidget);
    expect(find.textContaining('Location recorded'), findsOneWidget);
    expect(find.textContaining('37.7749'), findsNothing);
    expect(find.textContaining('-122.4194'), findsNothing);
    expect(find.text('Saved locally - pending sync'), findsOneWidget);
  });

  testWidgets('does not let pending registrations shift official positions', (
    tester,
  ) async {
    final local = InMemoryLocalQueueDataSource();
    await local.insertClientLocally(
      buildClient(
        id: 'pending-client',
        name: 'Pending Client',
        createdAt: DateTime.utc(2026, 1, 1, 11),
        syncStatus: SyncStatus.pending,
      ),
    );
    await local.insertClientLocally(
      buildClient(
        id: 'synced-client',
        name: 'Synced Client',
        createdAt: DateTime.utc(2026, 1, 1, 12),
        syncStatus: SyncStatus.synced,
      ),
    );

    await pumpScreen(tester, local: local);

    final syncedCard = find.byKey(const Key('client-card-synced-client'));
    final pendingCard = find.byKey(const Key('client-card-pending-client'));

    expect(
      find.descendant(of: syncedCard, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: syncedCard, matching: find.text('2')),
      findsNothing,
    );
    expect(pendingCard, findsOneWidget);
    expect(find.text('Not official yet'), findsOneWidget);
  });

  testWidgets('registers a client from the UI with mocked geolocation', (
    tester,
  ) async {
    final local = InMemoryLocalQueueDataSource();
    await pumpScreen(
      tester,
      local: local,
      geolocation: FakeGeolocationService(buildPosition()),
      idGenerator: () => 'new-client',
      clock: () => DateTime.utc(2026, 1, 1, 12),
    );

    await tester.enterText(
      find.byKey(const Key('client-name-field')),
      'Jordan',
    );
    await tester.tap(find.byKey(const Key('add-client-button')));
    await tester.pumpAndSettle();

    expect(find.text('Jordan'), findsOneWidget);
    expect(find.text('Saved locally - pending sync'), findsOneWidget);

    final stored = await local.getClients();
    expect(stored, hasLength(1));
    expect(stored.single.name, 'Jordan');
    expect(stored.single.locationAccuracy, 10);
  });
}
