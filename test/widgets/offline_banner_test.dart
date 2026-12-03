import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:workshop6_waiting_queue/providers/connectivity_provider.dart';
import 'package:workshop6_waiting_queue/widgets/offline_banner.dart';

import '../helpers/fakes.dart';

void main() {
  Future<ConnectivityProvider> pumpBanner(
    WidgetTester tester,
    FakeConnectivityService service,
  ) async {
    final provider = ConnectivityProvider(
      service,
      debounceDuration: Duration.zero,
    );
    await provider.initialize();
    await provider.refresh();

    addTearDown(() async {
      provider.dispose();
      await service.close();
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<ConnectivityProvider>.value(
        value: provider,
        child: const MaterialApp(
          home: Scaffold(body: OfflineBanner()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return provider;
  }

  testWidgets('shows an offline banner when the network is unavailable', (
    tester,
  ) async {
    await pumpBanner(tester, FakeConnectivityService(connected: false));

    expect(find.textContaining('You are offline'), findsOneWidget);
    expect(find.byKey(const Key('offline-banner-offline')), findsOneWidget);
  });

  testWidgets('shows a distinct banner when only the backend is unreachable', (
    tester,
  ) async {
    await pumpBanner(tester, FakeConnectivityService(backendReachable: false));

    expect(
      find.textContaining('queue server cannot be reached'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('offline-banner-backendUnavailable')),
      findsOneWidget,
    );
  });

  testWidgets('hides the banner while online', (tester) async {
    await pumpBanner(tester, FakeConnectivityService());

    expect(find.textContaining('You are offline'), findsNothing);
    expect(
      find.byKey(const Key('offline-banner-online')),
      findsNothing,
    );
  });
}
