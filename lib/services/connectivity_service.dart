import 'package:connectivity_plus/connectivity_plus.dart';

/// Device connectivity and backend reachability.
///
/// Network availability (Wi-Fi/cellular) is not the same thing as the Supabase
/// backend being reachable. [isBackendReachable] performs a lightweight probe
/// supplied by the application layer.
abstract class ConnectivityService {
  Stream<bool> get networkChanges;

  Future<bool> hasNetwork();

  Future<bool> isBackendReachable();
}

class DeviceConnectivityService implements ConnectivityService {
  DeviceConnectivityService({
    Connectivity? connectivity,
    Future<bool> Function()? backendProbe,
  }) : this._(connectivity ?? Connectivity(), backendProbe);

  DeviceConnectivityService._(this._connectivity, this._backendProbe);

  final Connectivity _connectivity;
  final Future<bool> Function()? _backendProbe;

  @override
  Stream<bool> get networkChanges =>
      _connectivity.onConnectivityChanged.map(_isConnected).distinct();

  @override
  Future<bool> hasNetwork() async =>
      _isConnected(await _connectivity.checkConnectivity());

  @override
  Future<bool> isBackendReachable() async {
    final probe = _backendProbe;
    if (probe == null) {
      return true;
    }

    try {
      return await probe();
    } catch (_) {
      return false;
    }
  }

  bool _isConnected(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
