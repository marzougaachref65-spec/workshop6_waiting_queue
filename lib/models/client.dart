import 'sync_status.dart';

/// A waiting queue registration.
///
/// Business data: [id], [name], [lat], [lng], [locationAccuracy],
/// [locationCapturedAt] and [createdAt].
///
/// Local synchronization metadata: [syncStatus] and [lastSyncError]. These are
/// stored in SQLite but never sent to Supabase.
class Client {
  const Client({
    required this.id,
    required this.name,
    required this.createdAt,
    this.lat,
    this.lng,
    this.locationAccuracy,
    this.locationCapturedAt,
    this.syncStatus = SyncStatus.pending,
    this.lastSyncError,
  });

  final String id;
  final String name;
  final double? lat;
  final double? lng;
  final double? locationAccuracy;
  final DateTime? locationCapturedAt;
  final DateTime createdAt;
  final SyncStatus syncStatus;
  final String? lastSyncError;

  bool get hasLocation => lat != null && lng != null;

  bool get isSynced => syncStatus == SyncStatus.synced;

  bool get isPending => syncStatus != SyncStatus.synced;

  Client copyWith({
    String? id,
    String? name,
    double? lat,
    double? lng,
    double? locationAccuracy,
    DateTime? locationCapturedAt,
    DateTime? createdAt,
    SyncStatus? syncStatus,
    String? lastSyncError,
    bool clearLastSyncError = false,
  }) {
    return Client(
      id: id ?? this.id,
      name: name ?? this.name,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      locationAccuracy: locationAccuracy ?? this.locationAccuracy,
      locationCapturedAt: locationCapturedAt ?? this.locationCapturedAt,
      createdAt: createdAt ?? this.createdAt,
      syncStatus: syncStatus ?? this.syncStatus,
      lastSyncError: clearLastSyncError
          ? null
          : (lastSyncError ?? this.lastSyncError),
    );
  }

  /// Business payload sent to Supabase. Local synchronization metadata is
  /// deliberately excluded so server business data stays separate.
  Map<String, Object?> toRemoteMap() {
    return {
      'id': id,
      'name': name,
      'lat': lat,
      'lng': lng,
      if (locationAccuracy != null) 'location_accuracy_m': locationAccuracy,
      if (locationCapturedAt != null)
        'location_captured_at': locationCapturedAt!.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  /// Full SQLite row, including local-only synchronization metadata.
  Map<String, Object?> toLocalMap() {
    return {
      ...toRemoteMap(),
      'sync_status': syncStatus.name,
      'last_sync_error': lastSyncError,
    };
  }

  factory Client.fromSupabaseMap(Map<String, dynamic> map) {
    return Client(
      id: map['id'].toString(),
      name: map['name'] as String,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      locationAccuracy: (map['location_accuracy_m'] as num?)?.toDouble(),
      locationCapturedAt: _parseDate(map['location_captured_at']),
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStatus: SyncStatus.synced,
    );
  }

  factory Client.fromLocalMap(Map<String, dynamic> map) {
    return Client(
      id: map['id'] as String,
      name: map['name'] as String,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      locationAccuracy: (map['location_accuracy_m'] as num?)?.toDouble(),
      locationCapturedAt: _parseDate(map['location_captured_at']),
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStatus: SyncStatus.values.firstWhere(
        (status) => status.name == map['sync_status'],
        orElse: () => SyncStatus.pending,
      ),
      lastSyncError: map['last_sync_error'] as String?,
    );
  }

  /// Backwards-compatible alias for [Client.fromLocalMap].
  factory Client.fromMap(Map<String, dynamic> map) => Client.fromLocalMap(map);

  /// Backwards-compatible alias for [Client.toLocalMap].
  Map<String, Object?> toMap() => toLocalMap();

  static DateTime? _parseDate(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}
