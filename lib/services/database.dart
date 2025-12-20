import 'package:postgres/postgres.dart';
import '../models/pnode.dart';

class Database {
  final Endpoint endpoint;
  final bool requireSsl;
  Connection? _connection;

  Database({
    required String host,
    required int port,
    required String database,
    required String username,
    required String password,
    this.requireSsl = false,
  }) : endpoint = Endpoint(
          host: host,
          port: port,
          database: database,
          username: username,
          password: password,
        );

  // Helper to convert various types to int
  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  // Helper to convert various types to double
  static double _toDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  Future<void> connect() async {
    _connection = await Connection.open(
      endpoint,
      settings: ConnectionSettings(
        sslMode: requireSsl ? SslMode.require : SslMode.disable,
      ),
    );
    await _initializeSchema();
  }

  /// Ensures connection is open, reconnects if necessary
  Future<void> _ensureConnection() async {
    if (_connection != null) {
      // Try to ping the existing connection
      try {
        await _connection!.execute('SELECT 1');
        return; // Connection is alive
      } catch (e) {
        print('[Database] Connection lost ($e), will reconnect...');
        try {
          await _connection!.close();
        } catch (_) {
          // Ignore close errors
        }
        _connection = null;
      }
    }

    // (Re)connect
    print('[Database] Opening new connection...');
    _connection = await Connection.open(
      endpoint,
      settings: ConnectionSettings(
        sslMode: requireSsl ? SslMode.require : SslMode.disable,
        queryTimeout: const Duration(seconds: 30),
      ),
    );
    print('[Database] Connection established.');
  }

  Future<void> _initializeSchema() async {
    await _connection!.execute('''
      CREATE TABLE IF NOT EXISTS pnode_snapshots (
        id SERIAL PRIMARY KEY,
        pubkey TEXT NOT NULL,
        address TEXT NOT NULL,
        is_public BOOLEAN NOT NULL,
        storage_committed BIGINT NOT NULL,
        storage_used BIGINT NOT NULL,
        storage_usage_percent DOUBLE PRECISION NOT NULL,
        uptime INTEGER NOT NULL,
        last_seen_timestamp BIGINT NOT NULL,
        version TEXT NOT NULL,
        rpc_port INTEGER NOT NULL,
        captured_at TIMESTAMP NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        city TEXT,
        region TEXT,
        region_code TEXT,
        country TEXT,
        country_code TEXT,
        latitude DOUBLE PRECISION,
        longitude DOUBLE PRECISION,
        timezone TEXT,
        isp TEXT,
        org TEXT
      );
    ''');

    await _connection!.execute('''
      CREATE INDEX IF NOT EXISTS idx_pnode_pubkey 
      ON pnode_snapshots(pubkey);
    ''');

    await _connection!.execute('''
      CREATE INDEX IF NOT EXISTS idx_pnode_captured_at 
      ON pnode_snapshots(captured_at DESC);
    ''');

    await _connection!.execute('''
      CREATE INDEX IF NOT EXISTS idx_pnode_pubkey_captured 
      ON pnode_snapshots(pubkey, captured_at DESC);
    ''');

    // Add geolocation columns if they don't exist (migration for existing DBs)
    await _addColumnIfNotExists('city', 'TEXT');
    await _addColumnIfNotExists('region', 'TEXT');
    await _addColumnIfNotExists('region_code', 'TEXT');
    await _addColumnIfNotExists('country', 'TEXT');
    await _addColumnIfNotExists('country_code', 'TEXT');
    await _addColumnIfNotExists('latitude', 'DOUBLE PRECISION');
    await _addColumnIfNotExists('longitude', 'DOUBLE PRECISION');
    await _addColumnIfNotExists('timezone', 'TEXT');
    await _addColumnIfNotExists('isp', 'TEXT');
    await _addColumnIfNotExists('org', 'TEXT');
  }

  Future<void> _addColumnIfNotExists(String column, String type) async {
    try {
      await _connection!.execute('''
        ALTER TABLE pnode_snapshots ADD COLUMN IF NOT EXISTS $column $type;
      ''');
    } catch (e) {
      // Column might already exist, ignore
    }
  }

  Future<void> insertSnapshot(List<PNode> nodes) async {
    await _ensureConnection();

    final values = nodes
        .map(
          (node) => '('
              "'${_escape(node.pubkey)}',"
              "'${_escape(node.address)}',"
              '${node.isPublic},'
              '${node.storageCommitted},'
              '${node.storageUsed},'
              '${node.storageUsagePercent},'
              '${node.uptime},'
              '${node.lastSeenTimestamp},'
              "'${_escape(node.version)}',"
              '${node.rpcPort},'
              "'${node.capturedAt.toIso8601String()}',"
              "${node.city != null ? "'${_escape(node.city!)}'" : 'NULL'},"
              "${node.region != null ? "'${_escape(node.region!)}'" : 'NULL'},"
              "${node.regionCode != null ? "'${_escape(node.regionCode!)}'" : 'NULL'},"
              "${node.country != null ? "'${_escape(node.country!)}'" : 'NULL'},"
              "${node.countryCode != null ? "'${_escape(node.countryCode!)}'" : 'NULL'},"
              '${node.latitude ?? 'NULL'},'
              '${node.longitude ?? 'NULL'},'
              "${node.timezone != null ? "'${_escape(node.timezone!)}'" : 'NULL'},"
              "${node.isp != null ? "'${_escape(node.isp!)}'" : 'NULL'},"
              "${node.org != null ? "'${_escape(node.org!)}'" : 'NULL'}"
              ')',
        )
        .join(',');

    await _connection!.execute('''
      INSERT INTO pnode_snapshots 
      (pubkey, address, is_public, storage_committed, storage_used, 
       storage_usage_percent, uptime, last_seen_timestamp, version, 
       rpc_port, captured_at, city, region, region_code, country, 
       country_code, latitude, longitude, timezone, isp, org)
      VALUES $values
    ''');
  }

  /// Escape single quotes for SQL
  static String _escape(String value) => value.replaceAll("'", "''");

  Future<List<Map<String, dynamic>>> getLatestSnapshot() async {
    await _ensureConnection();

    final since = DateTime.now().toUtc().subtract(const Duration(hours: 24));

    // Get latest snapshot with uptime score calculated from last 24 hours
    // This gives more accurate real-time health status
    final result = await _connection!.execute('''
      WITH latest AS (
        SELECT DISTINCT ON (pubkey)
          pubkey, address, is_public, storage_committed, storage_used,
          storage_usage_percent, uptime, last_seen_timestamp, version,
          rpc_port, captured_at, city, region, region_code, country,
          country_code, latitude, longitude, timezone, isp, org
        FROM pnode_snapshots
        ORDER BY pubkey, captured_at DESC
      ),
      uptime_calc AS (
        SELECT 
          pubkey,
          COUNT(*) as total_snapshots,
          MIN(captured_at) as first_seen,
          MAX(captured_at) as last_seen
        FROM pnode_snapshots
        WHERE captured_at >= '${since.toIso8601String()}'
        GROUP BY pubkey
      )
      SELECT 
        l.pubkey, l.address, l.is_public, l.storage_committed, l.storage_used,
        l.storage_usage_percent, l.uptime, l.last_seen_timestamp, l.version,
        l.rpc_port, l.captured_at, l.city, l.region, l.region_code, l.country,
        l.country_code, l.latitude, l.longitude, l.timezone, l.isp, l.org,
        COALESCE(
          CASE 
            WHEN u.total_snapshots IS NULL THEN 0
            WHEN u.first_seen IS NOT NULL AND u.last_seen IS NOT NULL 
              AND EXTRACT(EPOCH FROM (u.last_seen - u.first_seen)) / 60 > 0
            THEN LEAST(100, (u.total_snapshots::float / (EXTRACT(EPOCH FROM (u.last_seen - u.first_seen)) / 60)) * 100)
            WHEN u.total_snapshots >= 10 THEN 100
            ELSE 0
          END,
          0
        ) as uptime_score
      FROM latest l
      LEFT JOIN uptime_calc u ON l.pubkey = u.pubkey
      ORDER BY l.pubkey
    ''');

    return result
        .map((row) => {
              'pubkey': row[0],
              'address': row[1],
              'is_public': row[2],
              'storage_committed': row[3],
              'storage_used': row[4],
              'storage_usage_percent': row[5],
              'uptime': row[6],
              'last_seen_timestamp': row[7],
              'version': row[8],
              'rpc_port': row[9],
              'captured_at': (row[10] as DateTime).toIso8601String(),
              'city': row[11],
              'region': row[12],
              'region_code': row[13],
              'country': row[14],
              'country_code': row[15],
              'latitude': row[16],
              'longitude': row[17],
              'timezone': row[18],
              'isp': row[19],
              'org': row[20],
              'uptime_score': _toDouble(row[21]),
              'location_display':
                  _formatLocation(row[11] as String?, row[14] as String?),
            })
        .toList();
  }

  static String _formatLocation(String? city, String? country) {
    if (city != null &&
        city.isNotEmpty &&
        country != null &&
        country.isNotEmpty) {
      return '$city, $country';
    } else if (country != null && country.isNotEmpty) {
      return country;
    } else if (city != null && city.isNotEmpty) {
      return city;
    }
    return 'Unknown';
  }

  Future<Map<String, dynamic>> getNetworkStats() async {
    await _ensureConnection();

    final result = await _connection!.execute('''
      WITH latest AS (
        SELECT DISTINCT ON (pubkey) *
        FROM pnode_snapshots
        ORDER BY pubkey, captured_at DESC
      )
      SELECT 
        COUNT(*) as total_nodes,
        SUM(CASE WHEN is_public THEN 1 ELSE 0 END) as public_nodes,
        SUM(storage_committed) as total_committed,
        SUM(storage_used) as total_used,
        AVG(storage_usage_percent) as avg_usage_percent,
        AVG(uptime) as avg_uptime_seconds,
        COUNT(CASE WHEN (EXTRACT(EPOCH FROM (CURRENT_TIMESTAMP - to_timestamp(last_seen_timestamp))) / 60) < 5 THEN 1 END) as online_nodes
      FROM latest
    ''');

    final row = result.first;
    final totalNodes = _toInt(row[0]);
    final publicNodes = _toInt(row[1]);
    final privateNodes = totalNodes - publicNodes;
    final totalCommitted = _toInt(row[2]);
    final totalUsed = _toInt(row[3]);
    final avgUsagePercent = _toDouble(row[4]);
    final avgUptimeSeconds = _toDouble(row[5]);
    final onlineNodes = _toInt(row[6]);

    // Calculate storage percent
    final totalStoragePercent =
        totalCommitted > 0 ? (totalUsed / totalCommitted * 100) : 0.0;

    // Calculate uptime percentage (online nodes / total nodes * 100)
    final uptimePercent =
        totalNodes > 0 ? (onlineNodes / totalNodes * 100) : 0.0;

    // Calculate offline nodes
    final offlineNodes = totalNodes - onlineNodes;

    // Dynamic health score based on:
    // - 50% weight: uptime percentage
    // - 30% weight: active nodes ratio
    // - 20% weight: storage efficiency
    final storageScore = totalStoragePercent > 0
        ? (100 - totalStoragePercent).clamp(0, 100)
        : 100;
    final healthScore = totalNodes > 0
        ? (uptimePercent * 0.5 +
            (onlineNodes / totalNodes * 100) * 0.3 +
            storageScore * 0.2)
        : 0.0;

    return {
      'total_nodes': totalNodes,
      'active_nodes': onlineNodes,
      'public_nodes': publicNodes,
      'private_nodes': privateNodes,
      'offline_nodes': offlineNodes,
      'total_storage_committed': totalCommitted,
      'total_storage_used': totalUsed,
      'total_storage_percent': totalStoragePercent,
      'average_usage_percent': avgUsagePercent,
      'avg_uptime': uptimePercent, // Now a percentage 0-100
      'avg_uptime_seconds': avgUptimeSeconds.toInt(), // Keep raw seconds too
      'network_health_score': healthScore.clamp(0, 100),
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<List<Map<String, dynamic>>> getNodeHistory(
    String pubkey, {
    Duration? duration,
  }) async {
    await _ensureConnection();

    final since = duration != null
        ? DateTime.now().toUtc().subtract(duration)
        : DateTime.now().toUtc().subtract(const Duration(days: 7));

    final result = await _connection!.execute(
      Sql.named('''
      SELECT 
        pubkey, address, is_public, storage_committed, storage_used,
        storage_usage_percent, uptime, last_seen_timestamp, version,
        rpc_port, captured_at, city, region, region_code, country,
        country_code, latitude, longitude, timezone, isp, org
      FROM pnode_snapshots
      WHERE pubkey = @pubkey AND captured_at >= @since
      ORDER BY captured_at DESC
      LIMIT 1000
    '''),
      parameters: {
        'pubkey': pubkey,
        'since': since,
      },
    );

    return result
        .map((row) => {
              'pubkey': row[0],
              'address': row[1],
              'is_public': row[2],
              'storage_committed': row[3],
              'storage_used': row[4],
              'storage_usage_percent': row[5],
              'uptime': row[6],
              'last_seen_timestamp': row[7],
              'version': row[8],
              'rpc_port': row[9],
              'captured_at': (row[10] as DateTime).toIso8601String(),
              'city': row[11],
              'region': row[12],
              'region_code': row[13],
              'country': row[14],
              'country_code': row[15],
              'latitude': row[16],
              'longitude': row[17],
              'timezone': row[18],
              'isp': row[19],
              'org': row[20],
              'location_display':
                  _formatLocation(row[11] as String?, row[14] as String?),
            })
        .toList();
  }

  Future<Map<String, dynamic>> getUptimeStats(String pubkey) async {
    await _ensureConnection();

    final since = DateTime.now().toUtc().subtract(const Duration(days: 7));

    final result = await _connection!.execute(
      Sql.named('''
      SELECT 
        COUNT(*) as total_snapshots,
        AVG(uptime) as avg_uptime,
        MIN(captured_at) as first_seen,
        MAX(captured_at) as last_seen
      FROM pnode_snapshots
      WHERE pubkey = @pubkey AND captured_at >= @since
    '''),
      parameters: {
        'pubkey': pubkey,
        'since': since,
      },
    );

    if (result.isEmpty) {
      return {
        'pubkey': pubkey,
        'uptime_score': 0.0,
        'total_snapshots': 0,
        'avg_uptime_seconds': 0,
      };
    }

    final row = result.first;
    // Handle potential String/int/BigInt type from postgres
    final totalSnapshots = _toInt(row[0]);
    final avgUptime = _toDouble(row[1]);
    final firstSeen = row[2] as DateTime?;
    final lastSeen = row[3] as DateTime?;

    double uptimeScore = 0.0;
    if (firstSeen != null && lastSeen != null) {
      final totalDuration = lastSeen.difference(firstSeen);
      final expectedSnapshots = totalDuration.inMinutes;
      if (expectedSnapshots > 0) {
        uptimeScore = (totalSnapshots / expectedSnapshots * 100).clamp(0, 100);
      }
    }

    return {
      'pubkey': pubkey,
      'uptime_score': uptimeScore,
      'total_snapshots': totalSnapshots,
      'avg_uptime_seconds': avgUptime.toInt(),
      'first_seen': firstSeen?.toIso8601String(),
      'last_seen': lastSeen?.toIso8601String(),
    };
  }

  Future<List<Map<String, dynamic>>> getVersionDistribution() async {
    await _ensureConnection();

    final result = await _connection!.execute('''
      WITH latest AS (
        SELECT DISTINCT ON (pubkey) version
        FROM pnode_snapshots
        ORDER BY pubkey, captured_at DESC
      )
      SELECT version, COUNT(*) as count
      FROM latest
      GROUP BY version
      ORDER BY count DESC
    ''');

    return result
        .map((row) => {
              'version': row[0],
              'count': row[1],
            })
        .toList();
  }

  Future<void> cleanupOldSnapshots(
      {Duration retention = const Duration(days: 30)}) async {
    await _ensureConnection();

    final cutoff = DateTime.now().toUtc().subtract(retention);
    await _connection!.execute(
      Sql.named('''
      DELETE FROM pnode_snapshots 
      WHERE captured_at < @cutoff
    '''),
      parameters: {'cutoff': cutoff},
    );
  }

  Future<void> close() async {
    await _connection?.close();
    _connection = null;
  }
}
