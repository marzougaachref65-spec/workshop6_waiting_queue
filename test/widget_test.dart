import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workshop6_waiting_queue/main.dart';
import 'package:workshop6_waiting_queue/repositories/queue_repository.dart';

import 'helpers/fakes.dart';

void main() {
  AppServices buildServices(FakeConnectivityService connectivityService) {
    return AppServices(
      repository: QueueRepository(
        localService: InMemoryLocalQueueDataSource(),
      ),
      connectivityService: connectivityService,
    );
  }

  testWidgets('boots the shared waiting queue application', (tester) async {
    final local = InMemoryLocalQueueDataSource();
    final repository = QueueRepository(localService: local);
    final connectivityService = FakeConnectivityService(connected: false);
    addTearDown(connectivityService.close);

    await tester.pumpWidget(
      WaitingQueueApp(
        repository: repository,
        connectivityService: connectivityService,
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Shared Waiting Queue'), findsOneWidget);
    expect(find.text('The waiting room is empty'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows a visible loading frame while initializing', (
    tester,
  ) async {
    final completer = Completer<AppServices>();
    final connectivityService = FakeConnectivityService(connected: false);
    addTearDown(connectivityService.close);

    await tester.pumpWidget(Workshop6App(bootstrap: () => completer.future));
    await tester.pump();

    expect(find.byKey(const Key('startup-loading')), findsOneWidget);
    expect(find.textContaining('Preparing the shared waiting queue'), findsOneWidget);

    completer.complete(buildServices(connectivityService));
    await tester.pumpAndSettle();

    expect(find.text('The waiting room is empty'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows a startup error with retry instead of a white screen', (
    tester,
  ) async {
    var attempts = 0;
    final connectivityService = FakeConnectivityService(connected: false);
    addTearDown(connectivityService.close);

    await tester.pumpWidget(
      Workshop6App(
        bootstrap: () async {
          attempts++;
          if (attempts == 1) {
            throw StateError('database unavailable');
          }
          return buildServices(connectivityService);
        },
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('startup-error')), findsOneWidget);
    expect(find.textContaining('database unavailable'), findsOneWidget);

    await tester.tap(find.byKey(const Key('startup-retry-button')));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('The waiting room is empty'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
