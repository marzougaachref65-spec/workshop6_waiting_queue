import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'providers/connectivity_provider.dart';
import 'providers/queue_provider.dart';
import 'repositories/queue_repository.dart';
import 'screens/queue_screen.dart';
import 'services/connectivity_service.dart';
import 'services/geolocation_service.dart';
import 'services/local_queue_service.dart';
import 'services/remote_client_repository.dart';
import 'services/supabase_client_repository.dart';
import 'services/sync_service.dart';

typedef AppBootstrap = Future<AppServices> Function();

/// Fully initialized dependencies needed by the waiting queue application.
class AppServices {
  const AppServices({
    required this.repository,
    required this.connectivityService,
  });

  final QueueRepository repository;
  final ConnectivityService connectivityService;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Workshop6App());
}

/// Mounts a visible frame immediately, then initializes dependencies.
///
/// Initialization failures are shown with a retry action instead of leaving the
/// native window blank before [runApp] is reached.
class Workshop6App extends StatefulWidget {
  const Workshop6App({super.key, this.bootstrap});

  final AppBootstrap? bootstrap;

  @override
  State<Workshop6App> createState() => _Workshop6AppState();
}

class _Workshop6AppState extends State<Workshop6App> {
  late Future<AppServices> _services;

  @override
  void initState() {
    super.initState();
    _services = _runBootstrap();
  }

  Future<AppServices> _runBootstrap() {
    final bootstrap = widget.bootstrap;
    return bootstrap != null ? bootstrap() : _initializeApp();
  }

  void _retry() {
    setState(() {
      _services = _runBootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppServices>(
      future: _services,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _StartupFrame(
            child: _StartupLoading(key: Key('startup-loading')),
          );
        }

        if (snapshot.hasError) {
          return _StartupFrame(
            child: _StartupError(
              key: const Key('startup-error'),
              error: snapshot.error!,
              onRetry: _retry,
            ),
          );
        }

        final services = snapshot.requireData;
        return WaitingQueueApp(
          repository: services.repository,
          connectivityService: services.connectivityService,
        );
      },
    );
  }
}

Future<AppServices> _initializeApp() async {
  _initializeDatabaseFactory();

  RemoteClientRepository? remoteRepository;
  if (SupabaseConfig.hasPrivilegedKey) {
    debugPrint(
      'Supabase configuration rejected: supply a publishable (anon) key, not a '
      'secret or service_role key. Running in local-only mode.',
    );
  }

  if (SupabaseConfig.isConfigured) {
    if (_supabaseInitialized) {
      remoteRepository = SupabaseClientRepository(Supabase.instance.client);
    } else {
      try {
        await Supabase.initialize(
          url: SupabaseConfig.url,
          anonKey: SupabaseConfig.anonKey,
        );
        _supabaseInitialized = true;
        remoteRepository = SupabaseClientRepository(Supabase.instance.client);
      } catch (error, stackTrace) {
        debugPrint(
          'Supabase initialization failed. Continuing in local-only mode: '
          '$error\n$stackTrace',
        );
        remoteRepository = null;
      }
    }
  }

  final localService = await LocalQueueService.open();
  final repository = QueueRepository(
    localService: localService,
    remoteRepository: remoteRepository,
  );
  final connectivityService = DeviceConnectivityService(
    backendProbe: remoteRepository == null
        ? null
        : () async {
            try {
              await remoteRepository!.fetchPage(offset: 0, limit: 1);
              return true;
            } catch (_) {
              return false;
            }
          },
  );

  return AppServices(
    repository: repository,
    connectivityService: connectivityService,
  );
}

bool _supabaseInitialized = false;

void _initializeDatabaseFactory() {
  if (kIsWeb) {
    return;
  }

  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
    case TargetPlatform.linux:
    case TargetPlatform.macOS:
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      break;
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.fuchsia:
      break;
  }
}

ThemeData _buildTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    useMaterial3: true,
  );
}

class _StartupFrame extends StatelessWidget {
  const _StartupFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Shared Waiting Queue',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      home: Scaffold(body: SafeArea(child: child)),
    );
  }
}

class _StartupLoading extends StatelessWidget {
  const _StartupLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Preparing the shared waiting queue…'),
        ],
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 56, color: colorScheme.error),
            const SizedBox(height: 16),
            Text(
              'Could not start the waiting queue',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('startup-retry-button'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class WaitingQueueApp extends StatelessWidget {
  const WaitingQueueApp({
    super.key,
    required this.repository,
    required this.connectivityService,
  });

  final QueueRepository repository;
  final ConnectivityService connectivityService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => ConnectivityProvider(connectivityService)..initialize(),
        ),
        ChangeNotifierProvider(
          create: (context) => QueueProvider(
            repository: repository,
            syncService: SyncService(repository),
            geolocationService: const GeolocationService(),
            connectivityProvider: context.read<ConnectivityProvider>(),
          )..initialize(),
        ),
      ],
      child: MaterialApp(
        title: 'Shared Waiting Queue',
        debugShowCheckedModeBanner: false,
        theme: _buildTheme(),
        home: const QueueScreen(),
      ),
    );
  }
}
