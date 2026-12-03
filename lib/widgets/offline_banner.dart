import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_connectivity.dart';
import '../providers/connectivity_provider.dart';

/// Reusable banner that distinguishes network loss from backend unavailability.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.select<ConnectivityProvider, AppConnectivity>(
      (provider) => provider.status,
    );

    if (status == AppConnectivity.online) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final IconData icon;
    final String message;
    final Color background;
    final Color foreground;

    switch (status) {
      case AppConnectivity.checking:
        icon = Icons.wifi_find;
        message = 'Checking the connection to the shared queue…';
        background = colorScheme.surfaceContainerHighest;
        foreground = colorScheme.onSurfaceVariant;
        break;
      case AppConnectivity.offline:
        icon = Icons.cloud_off;
        message =
            'You are offline. New registrations are saved on this device and '
            'will sync when the connection returns.';
        background = colorScheme.errorContainer;
        foreground = colorScheme.onErrorContainer;
        break;
      case AppConnectivity.backendUnavailable:
        icon = Icons.cloud_off;
        message =
            'The network is available, but the queue server cannot be '
            'reached. Registrations will sync later.';
        background = colorScheme.tertiaryContainer;
        foreground = colorScheme.onTertiaryContainer;
        break;
      case AppConnectivity.online:
        return const SizedBox.shrink();
    }

    return Container(
      key: Key('offline-banner-${status.name}'),
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 20, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: foreground, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
