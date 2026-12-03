import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/client.dart';
import '../models/sync_status.dart';

abstract class LocalQueueDataSource {
  Future<void> insertClientLocally(Client client);

  Future<List<Client>> getClients();

  Future<List<Client>> getClientsPage({required int offset, required int limit});

  /// Registers that still need a server copy (pending, failed or interrupted).
  Future<List<Client>> getPendingClients();

  Future<List<Client>> getUnsyncedClients();

  Future<void> updateSyncStatus(
    String id,
    SyncStatus status, {
    String? error,
  });

  Future<void> markClientAsSynced(String id);

  Future<int> countClients();

  Future<void> deleteClient(String id);

  Future<void> close();
}

class LocalQueueService implements LocalQueueDataSource {
  LocalQueueService._(this._database);

  static const String databaseName = 'waiting_room.db';
  static const String table = 'local_clients';

  final Database _database;

  static Future<LocalQueueService> open({
    DatabaseFactory? databaseFactory,
    String? path,
    bool inMemory = false,
  }) async {
    final factory = databaseFactory ?? databaseFactoryOrNull;
    if (factory == null) {
      throw StateError(
        'No database factory available. Initialize sqflite or pass a '
        'databaseFactory such as databaseFactoryFfi in tests.',
      );
    }

    final databasePath = inMemory
        ? inMemoryDatabasePath
        : (path ?? await _defaultPath());

    final database = await factory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );

    return LocalQueueService._(database);
  }

  static Future<String> _defaultPath() async {
    final directory = await getApplicationSupportDirectory();
    return p.join(directory.path, databaseName);
  }

  static Future<void> _onCreate(Database database, int version) async {
    await database.execute('''
      CREATE TABLE $table (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        lat REAL,
        lng REAL,
        location_accuracy_m REAL,
        location_captured_at TEXT,
        created_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        last_sync_error TEXT
      )
    ''');
  }

  static Future<void> _onUpgrade(
    Database database,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await database.execute(
        'ALTER TABLE $table ADD COLUMN location_accuracy_m REAL',
      );
      await database.execute(
        'ALTER TABLE $table ADD COLUMN location_captured_at TEXT',
      );
      await database.execute(
        "ALTER TABLE $table ADD COLUMN sync_status TEXT NOT NULL "
        "DEFAULT 'pending'",
      );
      await database.execute(
        'ALTER TABLE $table ADD COLUMN last_sync_error TEXT',
      );
      await database.execute(
        "UPDATE $table SET sync_status = "
        "CASE WHEN is_synced = 1 THEN 'synced' ELSE 'pending' END",
      );
    }
  }

  @override
  Future<void> insertClientLocally(Client client) async {
    await _database.insert(
      table,
      client.toLocalMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Client>> getClients() async {
    final rows = await _database.query(
      table,
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(Client.fromLocalMap).toList(growable: false);
  }

  @override
  Future<List<Client>> getClientsPage({
    required int offset,
    required int limit,
  }) async {
    final rows = await _database.query(
      table,
      orderBy: 'created_at ASC, id ASC',
      limit: limit,
      offset: offset,
    );
    return rows.map(Client.fromLocalMap).toList(growable: false);
  }

  @override
  Future<List<Client>> getPendingClients() async {
    final rows = await _database.query(
      table,
      where: 'sync_status != ?',
      whereArgs: [SyncStatus.synced.name],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(Client.fromLocalMap).toList(growable: false);
  }

  @override
  Future<List<Client>> getUnsyncedClients() => getPendingClients();

  @override
  Future<void> updateSyncStatus(
    String id,
    SyncStatus status, {
    String? error,
  }) async {
    await _database.update(
      table,
      {'sync_status': status.name, 'last_sync_error': error},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> markClientAsSynced(String id) =>
      updateSyncStatus(id, SyncStatus.synced);

  @override
  Future<int> countClients() async {
    final result = await _database.rawQuery(
      'SELECT COUNT(*) AS count FROM $table',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  @override
  Future<void> deleteClient(String id) async {
    await _database.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> close() => _database.close();
}
