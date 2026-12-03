import 'package:flutter/material.dart';

import '../models/client.dart';
import '../models/sync_status.dart';

class ClientCard extends StatelessWidget {
  const ClientCard({
    super.key,
    required this.client,
    required this.position,
    required this.onDelete,
  });

  final Client client;
  final int position;
  final VoidCallback onDelete;

  String get _locationText {
    if (!client.hasLocation) {
      return 'Location not shared';
    }
    final accuracy = client.locationAccuracy;
    if (accuracy == null) {
      return 'Location recorded (optional)';
    }
    return 'Location recorded (optional, ±${accuracy.round()} m)';
  }

  ({IconData icon, String label, Color color}) _syncState(
    ColorScheme colorScheme,
  ) {
    switch (client.syncStatus) {
      case SyncStatus.pending:
        return (
          icon: Icons.cloud_upload_outlined,
          label: 'Saved locally - pending sync',
          color: colorScheme.tertiary,
        );
      case SyncStatus.syncing:
        return (
          icon: Icons.sync,
          label: 'Syncing with the server…',
          color: colorScheme.secondary,
        );
      case SyncStatus.synced:
        return (
          icon: Icons.cloud_done_outlined,
          label: 'Synced with the server',
          color: Colors.green.shade700,
        );
      case SyncStatus.failed:
        return (
          icon: Icons.cloud_off_outlined,
          label: 'Saved locally - sync failed, will retry',
          color: colorScheme.error,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final syncState = _syncState(colorScheme);

    return Card(
      key: Key('client-card-${client.id}'),
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: client.isSynced
              ? colorScheme.secondaryContainer
              : colorScheme.tertiaryContainer,
          foregroundColor: client.isSynced
              ? colorScheme.onSecondaryContainer
              : colorScheme.onTertiaryContainer,
          child: client.isSynced
              ? Text('$position')
              : const Icon(Icons.schedule, size: 20),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                client.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (!client.isSynced)
              Chip(
                label: const Text('Not official yet'),
                labelStyle: const TextStyle(fontSize: 11),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    client.hasLocation
                        ? Icons.place_outlined
                        : Icons.location_off_outlined,
                    size: 16,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(child: Text(_locationText)),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(syncState.icon, size: 16, color: syncState.color),
                  const SizedBox(width: 4),
                  Expanded(child: Text(syncState.label)),
                ],
              ),
            ],
          ),
        ),
        trailing: IconButton(
          key: Key('delete-client-${client.id}'),
          tooltip: 'Remove ${client.name}',
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline),
        ),
        isThreeLine: true,
      ),
    );
  }
}
