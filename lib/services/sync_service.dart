import '../models/sync_status.dart';
import '../repositories/queue_repository.dart';

class SyncResult {
  const SyncResult({
    this.synced = 0,
    this.failed = 0,
    this.skipped = false,
    this.remoteUnavailable = false,
    this.errorMessage,
  });

  final int synced;
  final int failed;
  final bool skipped;
  final bool remoteUnavailable;
  final String? errorMessage;

  bool get hasFailures => failed > 0;
}

/// Uploads every pending/failed registration one record at a time.
///
/// A failure on one record never blocks the others. Upserts use the local id as
/// the primary key, so a retry after an uncertain network failure cannot create
/// a duplicate server row.
class SyncService {
  SyncService(this._repository);

  final QueueRepository _repository;

  bool _isSyncing = false;

  bool get isSyncing => _isSyncing;

  Future<SyncResult> synchronize() async {
    if (!_repository.isRemoteEnabled) {
      return const SyncResult(remoteUnavailable: true);
    }

    if (_isSyncing) {
      return const SyncResult(skipped: true);
    }

    _isSyncing = true;
    var synced = 0;
    var failed = 0;

    try {
      final pending = await _repository.getPendingClients();

      for (final client in pending) {
        try {
          await _repository.updateSyncStatus(client.id, SyncStatus.syncing);
          await _repository.registerOnServer(client);
          await _repository.updateSyncStatus(client.id, SyncStatus.synced);
          synced++;
        } catch (error) {
          failed++;
          await _repository.updateSyncStatus(
            client.id,
            SyncStatus.failed,
            error: error.toString(),
          );
        }
      }

      return SyncResult(synced: synced, failed: failed);
    } catch (error) {
      return SyncResult(
        synced: synced,
        failed: failed + 1,
        errorMessage: error.toString(),
      );
    } finally {
      _isSyncing = false;
    }
  }
}
