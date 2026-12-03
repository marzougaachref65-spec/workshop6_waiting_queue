import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_connectivity.dart';
import '../models/client.dart';
import '../models/queue_state.dart';
import '../providers/connectivity_provider.dart';
import '../providers/queue_provider.dart';
import '../widgets/client_card.dart';
import '../widgets/loading_widget.dart';
import '../widgets/offline_banner.dart';
import '../widgets/queue_empty_widget.dart';
import '../widgets/queue_error_widget.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final TextEditingController _nameController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;
    if (position.pixels < position.maxScrollExtent - 200) {
      return;
    }

    final provider = context.read<QueueProvider>();
    if (provider.hasMore && !provider.isLoadingMore) {
      unawaited(provider.loadMore());
    }
  }

  Future<void> _addClient(QueueProvider provider) async {
    final name = _nameController.text;
    if (name.trim().isEmpty) {
      return;
    }

    _nameController.clear();
    FocusScope.of(context).unfocus();
    await provider.addClient(name);
  }

  Future<void> _confirmDelete(QueueProvider provider, Client client) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove client'),
        content: Text('Remove ${client.name} from the waiting queue?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (shouldDelete ?? false) {
      await provider.deleteClient(client.id);
    }
  }

  IconData _connectivityIcon(AppConnectivity status) {
    switch (status) {
      case AppConnectivity.checking:
        return Icons.wifi_find;
      case AppConnectivity.online:
        return Icons.cloud_done_outlined;
      case AppConnectivity.offline:
        return Icons.cloud_off;
      case AppConnectivity.backendUnavailable:
        return Icons.cloud_off_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<QueueProvider>();
    final connectivity = context.watch<ConnectivityProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shared Waiting Queue'),
        actions: [
          if (provider.isRemoteEnabled)
            IconButton(
              key: const Key('sync-now-button'),
              tooltip: connectivity.isOnline
                  ? 'Sync now'
                  : 'Waiting for the queue server',
              onPressed: provider.isSyncing || !connectivity.isOnline
                  ? null
                  : () => unawaited(provider.syncUnsyncedClients()),
              icon: provider.isSyncing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_sync_outlined),
            ),
          IconButton(
            key: const Key('connectivity-refresh-button'),
            tooltip: connectivity.status.label,
            onPressed: () => unawaited(connectivity.refresh()),
            icon: Icon(_connectivityIcon(connectivity.status)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const OfflineBanner(),
            if (provider.errorMessage != null &&
                provider.state != QueueState.error)
              _InlineErrorBanner(message: provider.errorMessage!),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('client-name-field'),
                          controller: _nameController,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _addClient(provider),
                          decoration: const InputDecoration(
                            labelText: 'Client name',
                            hintText: 'e.g. Alex Morgan',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        height: 56,
                        child: FilledButton.icon(
                          key: const Key('add-client-button'),
                          onPressed: provider.isAdding
                              ? null
                              : () => _addClient(provider),
                          icon: provider.isAdding
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.person_add_alt_1),
                          label: const Text('Add Client'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _QueueSummary(provider: provider),
                ],
              ),
            ),
            Expanded(child: _buildQueueBody(provider)),
          ],
        ),
      ),
    );
  }

  Widget _buildQueueBody(QueueProvider provider) {
    if (provider.isLoading && provider.clients.isEmpty) {
      return const LoadingWidget();
    }

    if (provider.state == QueueState.error && provider.clients.isEmpty) {
      return QueueErrorWidget(
        message: provider.errorMessage ?? 'The waiting queue could not be loaded.',
        onRetry: provider.refresh,
      );
    }

    if (provider.clients.isEmpty) {
      return const QueueEmptyWidget();
    }

    // Only server-confirmed registrations have official queue positions.
    // Pending local rows are shown but must not shift those positions.
    final officialPositions = <String, int>{};
    var officialPosition = 0;
    for (final client in provider.clients) {
      if (client.isSynced) {
        officialPosition++;
        officialPositions[client.id] = officialPosition;
      }
    }

    return RefreshIndicator(
      onRefresh: provider.refresh,
      child: ListView.separated(
        key: const Key('queue-list'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: provider.clients.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index == provider.clients.length) {
            return _QueueFooter(provider: provider);
          }

          final client = provider.clients[index];
          return ClientCard(
            client: client,
            position: officialPositions[client.id] ?? 0,
            onDelete: () => _confirmDelete(provider, client),
          );
        },
      ),
    );
  }
}

class _QueueSummary extends StatelessWidget {
  const _QueueSummary({required this.provider});

  final QueueProvider provider;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              child: const Icon(Icons.people_alt_outlined),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${provider.queueCount}',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Clients loaded',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const Spacer(),
            Chip(
              avatar: Icon(
                provider.pendingCount > 0
                    ? Icons.cloud_upload_outlined
                    : Icons.cloud_done_outlined,
                size: 16,
              ),
              label: Text(
                provider.isRemoteEnabled
                    ? '${provider.pendingCount} pending'
                    : 'Local only',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueFooter extends StatelessWidget {
  const _QueueFooter({required this.provider});

  final QueueProvider provider;

  @override
  Widget build(BuildContext context) {
    if (provider.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (provider.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: OutlinedButton.icon(
          key: const Key('load-more-button'),
          onPressed: () => unawaited(provider.loadMore()),
          icon: const Icon(Icons.expand_more),
          label: const Text('Load more'),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Text(
          'All registrations loaded.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  const _InlineErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      color: colorScheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_outlined,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
