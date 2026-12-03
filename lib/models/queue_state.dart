/// Lifecycle states for the shared waiting queue screen.
enum QueueState {
  initial,
  loading,
  loaded,
  empty,
  refreshing,
  loadingMore,
  error,
}
