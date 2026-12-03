import 'package:flutter_test/flutter_test.dart';
import 'package:workshop6_waiting_queue/models/app_connectivity.dart';
import 'package:workshop6_waiting_queue/providers/connectivity_provider.dart';

import '../helpers/fakes.dart';

void main() {
  test('reports offline when the device has no network', () async {
    final service = FakeConnectivityService(connected: false);
    final provider = ConnectivityProvider(
      service,
      debounceDuration: Duration.zero,
    );
    addTearDown(() async {
      provider.dispose();
      await service.close();
    });

    await provider.initialize();

    expect(provider.status, AppConnectivity.offline);
    expect(provider.isOffline, isTrue);
    expect(provider.hasNetwork, isFalse);
  });

  test('reports online when the network and backend are reachable', () async {
    final service = FakeConnectivityService();
    final provider = ConnectivityProvider(
      service,
      debounceDuration: Duration.zero,
    );
    addTearDown(() async {
      provider.dispose();
      await service.close();
    });

    await provider.initialize();
    await provider.refresh();

    expect(provider.status, AppConnectivity.online);
    expect(provider.isOnline, isTrue);
  });

  test('distinguishes network availability from backend availability', () async {
    final service = FakeConnectivityService(backendReachable: false);
    final provider = ConnectivityProvider(
      service,
      debounceDuration: Duration.zero,
    );
    addTearDown(() async {
      provider.dispose();
      await service.close();
    });

    await provider.initialize();
    await provider.refresh();

    expect(provider.status, AppConnectivity.backendUnavailable);
    expect(provider.hasNetwork, isTrue);
    expect(provider.isOnline, isFalse);
  });

  test('reacts to network changes and re-checks the backend', () async {
    final service = FakeConnectivityService();
    final provider = ConnectivityProvider(
      service,
      debounceDuration: Duration.zero,
    );
    addTearDown(() async {
      provider.dispose();
      await service.close();
    });

    await provider.initialize();
    await provider.refresh();
    expect(provider.status, AppConnectivity.online);

    service.emit(false);
    await Future<void>.delayed(Duration.zero);
    expect(provider.status, AppConnectivity.offline);

    service.backendReachable = true;
    service.emit(true);
    await waitUntil(
      () async => provider.status == AppConnectivity.online,
    );

    expect(provider.status, AppConnectivity.online);
  });
}
