import '../models/client.dart';
import '../models/sync_status.dart';
import '../services/local_queue_service.dart';
import '../services/remote_client_repository.dart';

/// Coordinates the local SQLite cache and the authoritative Supabase queue.
class QueueRepository {
  QueueRepository({required this.localService, this.remoteRepository});

  final LocalQueueDataSource localService;
  final RemoteClientRepository? remoteRepository;

  bool get isRemoteEnabled => remoteRepository != null;

  Future<List<Client>> getLocalPage({
    required int offset,
    required int limit,
  }) {
    return localService.getClientsPage(offset: offset, limit: limit);
  }

  Future<List<Client>> getAllLocal() => localService.getClients();

  Future<List<Client>> getPendingClients() => localService.getPendingClients();

  Future<int> countLocalClients() => localService.countClients();

  Future<void> saveLocal(Client client) =>
      localService.insertClientLocally(client);

  Future<void> deleteLocal(String id) => localService.deleteClient(id);

  Future<void> updateSyncStatus(
    String id,
    SyncStatus status, {
    String? error,
  }) {
    return localService.updateSyncStatus(id, status, error: error);
  }

  Future<void> registerOnServer(Client client) async {
    final remote = remoteRepository;
    if (remote == null) {
      throw StateError('Remote repository is not configured.');
    }
    await remote.upsertClient(client);
  }

  Future<void> deleteRemote(String id) async {
    final remote = remoteRepository;
    if (remote == null) {
      return;
    }
    await remote.deleteClient(id);
  }

  Future<List<Client>> fetchRemotePage({
    required int offset,
    required int limit,
  }) async {
    final remote = remoteRepository;
    if (remote == null) {
      return const <Client>[];
    }

    final page = await remote.fetchPage(offset: offset, limit: limit);
    await cacheRemoteClients(page);
    return page;
  }

  /// Persists server records locally as synced so they are never uploaded again.
  Future<void> cacheRemoteClients(Iterable<Client> clients) async {
    for (final client in clients) {
      await localService.insertClientLocally(
        client.copyWith(syncStatus: SyncStatus.synced),
      );
    }
  }

  Stream<List<Client>>? watchRemoteClients() =>
      remoteRepository?.watchClients();
}
