import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../models/app_connectivity.dart';
import '../models/client.dart';
import '../models/queue_state.dart';
import '../models/sync_status.dart';
import '../repositories/queue_repository.dart';
import '../services/geolocation_service.dart';
import '../services/sync_service.dart';
import 'connectivity_provider.dart';

class QueueProvider extends ChangeNotifier {
  QueueProvider({
    required this.repository,
    required this.syncService,
    required this.geolocationService,
    this.connectivityProvider,
    this.pageSize = 20,
    this.retryInterval = const Duration(seconds: 15),
    String Function()? idGenerator,
    DateTime Function()? clock,
  }) : _idGenerator = idGenerator ?? (() => const Uuid().v4()),
       _clock = clock ?? (() => DateTime.now()) {
    connectivityProvider?.addListener(_handleConnectivityChange);
  }

  final QueueRepository repository;
  final SyncService syncService;
  final GeolocationService geolocationService;
  final ConnectivityProvider? connectivityProvider;
  final int pageSize;
  final Duration retryInterval;
  final String Function() _idGenerator;
  final DateTime Function() _clock;

  final List<Client> _clients = <Client>[];
  QueueState _state = QueueState.initial;
  String? _errorMessage;
  bool _isAdding = false;
  bool _isSyncing = false;
  bool _syncRequested = false;
  bool _hasMore = false;
  bool _disposed = false;
  bool _initialized = false;
  int _pendingCount = 0;
  int _remoteOffset = 0;
  Future<void>? _activeSync;
  StreamSubscription<List<Client>>? _remoteSubscription;
  Timer? _retryTimer;
  AppConnectivity? _lastConnectivity;

  List<Client> get clients => List<Client>.unmodifiable(_clients);

  QueueState get state => _state;

  int get queueCount => _clients.length;

  int get pendingCount => _pendingCount;

  bool get isLoading =>
      _state == QueueState.initial || _state == QueueState.loading;

  bool get isRefreshing => _state == QueueState.refreshing;

  bool get isLoadingMore => _state == QueueState.loadingMore;

  bool get isEmpty => _state == QueueState.empty;

  bool get hasMore => _hasMore;

  bool get isAdding => _isAdding;

  bool get isSyncing => _isSyncing;

  bool get isRemoteEnabled => repository.isRemoteEnabled;

  String? get errorMessage => _errorMessage;

  /// Completes when the most recent synchronization attempt is done.
  Future<void> get syncCompletion => _activeSync ?? Future<void>.value();

  bool get _canReachBackend {
    final connectivity = connectivityProvider;
    if (connectivity == null) {
      return true;
    }
    return connectivity.status == AppConnectivity.online;
  }

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    _initialized = true;

    _state = QueueState.loading;
    _errorMessage = null;
    _safeNotify();

    try {
      await _refreshPendingCount();
      await _loadFirstPage();
      await _subscribeToRemote();

      if (repository.isRemoteEnabled) {
        _startRetryTimer();
      }

      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _safeNotify();

      if (repository.isRemoteEnabled && _canReachBackend) {
        unawaited(syncUnsyncedClients());
      }
    } catch (error) {
      _errorMessage = 'Could not load the waiting queue: $error';
      _state = QueueState.error;
      _safeNotify();
    }
  }

  Future<void> refresh() async {
    if (_state == QueueState.loading || _state == QueueState.refreshing) {
      return;
    }

    _state = QueueState.refreshing;
    _errorMessage = null;
    _safeNotify();

    try {
      await syncUnsyncedClients();
      await _loadFirstPage();
      await _refreshPendingCount();
      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
    } catch (error) {
      _errorMessage = 'Could not refresh the waiting queue: $error';
      _state = _clients.isEmpty ? QueueState.error : QueueState.loaded;
    }

    _safeNotify();
  }

  Future<void> loadMore() async {
    if (!_hasMore ||
        _state == QueueState.initial ||
        _state == QueueState.loading ||
        _state == QueueState.loadingMore ||
        _state == QueueState.refreshing) {
      return;
    }

    _state = QueueState.loadingMore;
    _safeNotify();

    var added = false;
    var more = false;

    try {
      if (repository.isRemoteEnabled && _canReachBackend) {
        final remotePage = await repository.fetchRemotePage(
          offset: _remoteOffset,
          limit: pageSize,
        );
        _remoteOffset += remotePage.length;
        more = remotePage.length == pageSize;
        if (remotePage.isNotEmpty) {
          _mergeClients(remotePage, fromRemote: true);
          added = true;
        }
      } else {
        final localPage = await repository.getLocalPage(
          offset: _clients.length,
          limit: pageSize,
        );
        more = localPage.length == pageSize;
        if (localPage.isNotEmpty) {
          _mergeClients(localPage);
          added = true;
        }
      }
    } catch (error) {
      _errorMessage = 'Could not load more registrations: $error';
      _state = _clients.isEmpty ? QueueState.error : QueueState.loaded;
      _safeNotify();
      return;
    }

    _hasMore = more;
    _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;

    if (!added) {
      _hasMore = false;
    }

    _safeNotify();
  }

  Future<void> addClient(String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      _errorMessage = 'Please enter a client name.';
      _safeNotify();
      return;
    }

    if (_isAdding) {
      return;
    }

    _isAdding = true;
    _errorMessage = null;
    _safeNotify();

    try {
      Position? position;
      try {
        position = await geolocationService.getCurrentPosition();
      } catch (_) {
        position = null;
      }

      final now = _clock();
      final client = Client(
        id: _idGenerator(),
        name: trimmedName,
        lat: position?.latitude,
        lng: position?.longitude,
        locationAccuracy: position?.accuracy,
        locationCapturedAt: position == null ? null : now,
        createdAt: now,
        syncStatus: SyncStatus.pending,
      );

      await repository.saveLocal(client);
      _mergeClients(<Client>[client]);
      await _refreshPendingCount();

      _isAdding = false;
      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _safeNotify();

      if (repository.isRemoteEnabled && _canReachBackend) {
        unawaited(syncUnsyncedClients());
      }
    } catch (error) {
      _isAdding = false;
      _errorMessage = 'Could not save the registration locally: $error';
      _safeNotify();
    }
  }

  Future<void> deleteClient(String id) async {
    try {
      await repository.deleteLocal(id);
      _clients.removeWhere((client) => client.id == id);
      await _refreshPendingCount();

      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _safeNotify();
    } catch (error) {
      _errorMessage = 'Could not remove the registration: $error';
      _safeNotify();
      return;
    }

    if (!repository.isRemoteEnabled || !_canReachBackend) {
      return;
    }

    try {
      await repository.deleteRemote(id);
    } catch (_) {
      _errorMessage =
          'Registration removed locally. The server copy will be cleaned up '
          'later.';
      _safeNotify();
    }
  }

  /// Uploads every pending/failed registration one by one.
  Future<void> syncUnsyncedClients() {
    if (!repository.isRemoteEnabled || !_canReachBackend) {
      return Future<void>.value();
    }

    if (_isSyncing) {
      _syncRequested = true;
      return _activeSync ?? Future<void>.value();
    }

    final future = _performSync();
    _activeSync = future;
    return future;
  }

  Future<void> _performSync() async {
    _isSyncing = true;
    _safeNotify();

    try {
      var shouldContinue = true;
      while (shouldContinue) {
        _syncRequested = false;
        final result = await syncService.synchronize();

        if (result.remoteUnavailable || result.skipped) {
          return;
        }

        await _refreshPendingCount();
        await _reloadLoadedWindow();

        if (result.hasFailures) {
          _errorMessage = _pendingCount > 0
              ? '$_pendingCount registration(s) saved locally and waiting to '
                    'sync.'
              : 'Some registrations could not be synced. They will be retried.';
        } else {
          _errorMessage = null;
        }

        _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;

        shouldContinue =
            _syncRequested &&
            _pendingCount > 0 &&
            repository.isRemoteEnabled &&
            _canReachBackend;
      }
    } catch (error) {
      _errorMessage = 'Synchronization failed: $error';
    } finally {
      _isSyncing = false;
      _syncRequested = false;
      _safeNotify();
    }
  }

  Future<void> _loadFirstPage() async {
    final localPage = await repository.getLocalPage(offset: 0, limit: pageSize);
    _clients
      ..clear()
      ..addAll(localPage);
    _remoteOffset = 0;
    _hasMore = localPage.length == pageSize;

    if (!repository.isRemoteEnabled || !_canReachBackend) {
      return;
    }

    try {
      final remotePage = await repository.fetchRemotePage(
        offset: 0,
        limit: pageSize,
      );
      _remoteOffset = remotePage.length;
      if (remotePage.isNotEmpty) {
        _mergeClients(remotePage, fromRemote: true);
      }
      _hasMore = _hasMore || remotePage.length == pageSize;
    } catch (error) {
      _errorMessage = 'Server refresh failed; showing local data. $error';
    }
  }

  Future<void> _reloadLoadedWindow() async {
    final limit = _clients.length < pageSize ? pageSize : _clients.length;
    final page = await repository.getLocalPage(offset: 0, limit: limit);
    _clients
      ..clear()
      ..addAll(page)
      ..sort(_compareClients);
  }

  Future<void> _refreshPendingCount() async {
    final pending = await repository.getPendingClients();
    _pendingCount = pending.length;
  }

  Future<void> _subscribeToRemote() async {
    final remoteStream = repository.watchRemoteClients();
    if (remoteStream == null) {
      return;
    }

    await _remoteSubscription?.cancel();

    try {
      _remoteSubscription = remoteStream.listen(
        (remoteClients) => unawaited(_handleRemoteClients(remoteClients)),
        onError: (_) {},
      );
    } catch (_) {
      _remoteSubscription = null;
    }
  }

  Future<void> _handleRemoteClients(List<Client> remoteClients) async {
    if (_disposed) {
      return;
    }

    try {
      await repository.cacheRemoteClients(remoteClients);
      await _reloadLoadedWindow();
      await _refreshPendingCount();

      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _safeNotify();
    } catch (_) {}
  }

  void _handleConnectivityChange() {
    final connectivity = connectivityProvider;
    if (connectivity == null || _disposed) {
      return;
    }

    final status = connectivity.status;
    final wasOnline = _lastConnectivity == AppConnectivity.online;
    _lastConnectivity = status;

    if (status == AppConnectivity.online && !wasOnline) {
      if (repository.isRemoteEnabled) {
        unawaited(_handleReconnect());
      }
    }
  }

  Future<void> _handleReconnect() async {
    if (_disposed || !repository.isRemoteEnabled) {
      return;
    }

    await syncUnsyncedClients();
    if (_disposed) {
      return;
    }

    try {
      await _loadFirstPage();
      await _refreshPendingCount();
      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _safeNotify();
    } catch (error) {
      _errorMessage = 'Could not refresh the queue after reconnecting: $error';
      _safeNotify();
    }
  }

  void _startRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(retryInterval, (_) {
      if (_disposed ||
          _isSyncing ||
          _pendingCount == 0 ||
          !_canReachBackend) {
        return;
      }
      unawaited(syncUnsyncedClients());
    });
  }

  void _mergeClients(Iterable<Client> incoming, {bool fromRemote = false}) {
    final byId = <String, Client>{
      for (final client in _clients) client.id: client,
    };

    for (final client in incoming) {
      final existing = byId[client.id];
      if (fromRemote) {
        byId[client.id] = client.copyWith(
          lat: client.lat ?? existing?.lat,
          lng: client.lng ?? existing?.lng,
          locationAccuracy: client.locationAccuracy ?? existing?.locationAccuracy,
          locationCapturedAt:
              client.locationCapturedAt ?? existing?.locationCapturedAt,
          syncStatus: SyncStatus.synced,
        );
      } else {
        byId[client.id] = client;
      }
    }

    _clients
      ..clear()
      ..addAll(byId.values)
      ..sort(_compareClients);
  }

  int _compareClients(Client a, Client b) {
    final byDate = a.createdAt.compareTo(b.createdAt);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    connectivityProvider?.removeListener(_handleConnectivityChange);
    _retryTimer?.cancel();
    unawaited(_remoteSubscription?.cancel());
    super.dispose();
  }
}
