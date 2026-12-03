import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/client.dart';
import 'remote_client_repository.dart';

class SupabaseClientRepository implements RemoteClientRepository {
  SupabaseClientRepository(this._client);

  static const String table = 'clients';

  final SupabaseClient _client;

  @override
  Future<void> upsertClient(Client client) async {
    await _client.from(table).upsert(client.toRemoteMap(), onConflict: 'id');
  }

  @override
  Future<void> deleteClient(String id) async {
    await _client.from(table).delete().eq('id', id);
  }

  @override
  Future<List<Client>> fetchPage({
    required int offset,
    required int limit,
  }) async {
    final rows = await _client
        .from(table)
        .select()
        .order('created_at', ascending: true)
        .order('id', ascending: true)
        .range(offset, offset + limit - 1);

    return rows
        .map((row) => Client.fromSupabaseMap(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Stream<List<Client>> watchClients() {
    return _client
        .from(table)
        .stream(primaryKey: ['id'])
        .order('created_at')
        .map(
          (rows) => rows
              .map(
                (row) => Client.fromSupabaseMap(Map<String, dynamic>.from(row)),
              )
              .toList(growable: false),
        );
  }
}
