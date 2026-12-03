import '../models/client.dart';

abstract class RemoteClientRepository {
  Future<void> upsertClient(Client client);

  Future<void> deleteClient(String id);

  /// Returns one authoritative server page ordered by `created_at`, then `id`.
  Future<List<Client>> fetchPage({required int offset, required int limit});

  /// Emits the current server rows whenever Realtime reports a change.
  Stream<List<Client>> watchClients();
}
