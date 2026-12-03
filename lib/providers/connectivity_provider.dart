import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_connectivity.dart';
import '../services/connectivity_service.dart';

/// Watches device network changes, debounces them, then probes the backend.
class ConnectivityProvider extends ChangeNotifier {
  ConnectivityProvider(
    this._service, {
    this.debounceDuration = const Duration(milliseconds: 400),
  });

  final ConnectivityService _service;
  final Duration debounceDuration;

  AppConnectivity _status = AppConnectivity.checking;
  StreamSubscription<bool>? _subscription;
  Timer? _debounceTimer;
  bool _checkingBackend = false;
  bool _checkAgain = false;
  bool _disposed = false;

  AppConnectivity get status => _status;

  bool get isOnline => _status.isOnline;

  bool get hasNetwork => _status.hasNetwork;

  bool get isOffline => _status.isOffline;

  Future<void> initialize() async {
    await _subscription?.cancel();
    _subscription = _service.networkChanges.listen(
      _handleNetworkChange,
      onError: (_) => _setStatus(AppConnectivity.checking),
    );

    final connected = await _service.hasNetwork();
    if (_disposed) {
      return;
    }
    _handleNetworkChange(connected);
  }

  /// Forces an immediate network + backend check.
  Future<void> refresh() async {
    _debounceTimer?.cancel();
    final connected = await _service.hasNetwork();
    if (_disposed) {
      return;
    }
    if (!connected) {
      _setStatus(AppConnectivity.offline);
      return;
    }
    await _checkBackend();
  }

  void _handleNetworkChange(bool connected) {
    if (_disposed) {
      return;
    }

    _debounceTimer?.cancel();

    if (!connected) {
      _setStatus(AppConnectivity.offline);
      return;
    }

    _setStatus(AppConnectivity.checking);
    _debounceTimer = Timer(debounceDuration, () {
      unawaited(_checkBackend());
    });
  }

  Future<void> _checkBackend() async {
    if (_disposed) {
      return;
    }

    if (_checkingBackend) {
      _checkAgain = true;
      return;
    }

    _checkingBackend = true;
    try {
      final reachable = await _service.isBackendReachable();
      if (_disposed) {
        return;
      }
      _setStatus(
        reachable ? AppConnectivity.online : AppConnectivity.backendUnavailable,
      );
    } catch (_) {
      if (!_disposed) {
        _setStatus(AppConnectivity.backendUnavailable);
      }
    } finally {
      _checkingBackend = false;
      if (_checkAgain && !_disposed) {
        _checkAgain = false;
        unawaited(_checkBackend());
      }
    }
  }

  void _setStatus(AppConnectivity status) {
    if (_status == status) {
      return;
    }
    _status = status;
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
