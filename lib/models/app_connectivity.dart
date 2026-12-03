/// Distinguishes device network availability from Supabase reachability.
enum AppConnectivity { checking, online, offline, backendUnavailable }

extension AppConnectivityX on AppConnectivity {
  bool get isOnline => this == AppConnectivity.online;

  bool get hasNetwork =>
      this == AppConnectivity.online ||
      this == AppConnectivity.backendUnavailable;

  bool get isOffline => this == AppConnectivity.offline;

  String get label {
    switch (this) {
      case AppConnectivity.checking:
        return 'Checking connection';
      case AppConnectivity.online:
        return 'Online';
      case AppConnectivity.offline:
        return 'Offline';
      case AppConnectivity.backendUnavailable:
        return 'Server unreachable';
    }
  }
}
