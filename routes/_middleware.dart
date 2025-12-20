import 'dart:io';
import 'package:dart_frog/dart_frog.dart';
import 'package:dotenv/dotenv.dart';
import '../lib/services/database.dart';
import '../lib/services/pnode_client.dart';
import '../lib/services/polling_service.dart';

late Database _database;
late PNodeClient _client;
late PollingService _polling;

Handler middleware(Handler handler) {
  return (context) async {
    // Handle CORS preflight OPTIONS requests
    if (context.request.method == HttpMethod.options) {
      return Response(
        statusCode: 200,
        headers: _corsHeaders,
      );
    }

    // Load .env if exists (development), otherwise use environment variables (production)
    final env = DotEnv();
    try {
      env.load();
    } catch (_) {
      // .env not found, will use Platform.environment
    }

    if (!_isInitialized) {
      try {
        // Parse DATABASE_URL if available (Fly.io format)
        final databaseUrl = Platform.environment['DATABASE_URL'];
        String host, database, username, password;
        int port;

        if (databaseUrl != null && databaseUrl.isNotEmpty) {
          // Parse postgresql://user:pass@host:port/dbname
          final uri = Uri.parse(databaseUrl);
          host = uri.host;
          port = uri.port == 0
              ? 5432
              : uri.port; // Default to 5432 if not specified
          database = uri.path.substring(1); // Remove leading /
          username = uri.userInfo.split(':')[0];
          password = uri.userInfo.split(':')[1];
        } else {
          // Fall back to individual env vars
          host =
              env['DB_HOST'] ?? Platform.environment['DB_HOST'] ?? 'localhost';
          port = int.parse(
              env['DB_PORT'] ?? Platform.environment['DB_PORT'] ?? '5432');
          database =
              env['DB_NAME'] ?? Platform.environment['DB_NAME'] ?? 'prism';
          username =
              env['DB_USER'] ?? Platform.environment['DB_USER'] ?? 'postgres';
          password =
              env['DB_PASSWORD'] ?? Platform.environment['DB_PASSWORD'] ?? '';
        }

        // Require SSL for production (DATABASE_URL set), disable for local dev
        final requireSsl = databaseUrl != null && databaseUrl.isNotEmpty;

        _database = Database(
          host: host,
          port: port,
          database: database,
          username: username,
          password: password,
          requireSsl: requireSsl,
        );

        await _database.connect();
        print('[Middleware] Database connected to $host:$port/$database');

        _client = PNodeClient();
        _polling = PollingService(
          client: _client,
          database: _database,
          interval: Duration(
            seconds: int.parse(env['POLL_INTERVAL_SECONDS'] ?? '60'),
          ),
        );

        await _polling.pollOnce();
        _polling.start();
        print('[Middleware] Polling service started');

        _isInitialized = true;
      } catch (e) {
        print('[Middleware] Warning: Could not initialize database: $e');
        print('[Middleware] Running in limited mode without persistence');
        _isInitialized = true; // Mark as initialized to skip retry
      }
    }

    // Get the response from the handler
    final response = await handler(
      context.provide<dynamic>(() => _database),
    );

    // Add CORS headers to all responses
    return response.copyWith(
      headers: {...response.headers, ..._corsHeaders},
    );
  };
}

const _corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Origin, Content-Type, Accept, Authorization',
  'Access-Control-Max-Age': '86400',
};

bool _isInitialized = false;

Future<void> cleanup() async {
  try {
    if (_isInitialized) {
      _polling.stop();
      _client.dispose();
      await _database.close();
    }
    print('[Middleware] Cleanup complete');
  } catch (e) {
    print('[Middleware] Cleanup warning: $e');
  }
}
