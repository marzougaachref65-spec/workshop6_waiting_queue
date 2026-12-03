/// Local-only synchronization state for a waiting queue registration.
///
/// This status never leaves the device as part of the Supabase business payload.
enum SyncStatus { pending, syncing, synced, failed }
