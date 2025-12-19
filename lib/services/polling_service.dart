import 'dart:async';
import '../services/pnode_client.dart';
import '../services/database.dart';
import '../services/geolocation_service.dart';
import '../models/pnode.dart';

class PollingService {
  final PNodeClient client;
  final Database database;
  final GeolocationService geolocationService;
  final Duration interval;
  Timer? _timer;
  bool _isRunning = false;
  bool _initialized = false;

  PollingService({
    required this.client,
    required this.database,
    GeolocationService? geolocationService,
    this.interval = const Duration(minutes: 1),
  }) : geolocationService = geolocationService ?? GeolocationService();

  Future<void> start() async {
    if (_isRunning) return;

    _isRunning = true;

    // Initialize geolocation cache from database on first start
    if (!_initialized) {
      await _initializeGeolocationCache();
      _initialized = true;
    }

    _poll();
    _timer = Timer.periodic(interval, (_) => _poll());
    print('[PollingService] Started polling every ${interval.inSeconds}s');
  }

  /// Load existing geolocation data from database to avoid redundant API calls
  Future<void> _initializeGeolocationCache() async {
    try {
      print(
          '[PollingService] Loading existing geolocation data from database...');
      final existingNodes = await database.getLatestSnapshot();
      geolocationService.preloadFromDatabase(existingNodes);
    } catch (e) {
      print(
          '[PollingService] Warning: Could not preload geolocation cache: $e');
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _isRunning = false;
    print('[PollingService] Stopped');
  }

  Future<void> _poll() async {
    try {
      print('[PollingService] Fetching pNodes...');
      final nodes = await client.fetchAllPNodes();
      print('[PollingService] Fetched ${nodes.length} nodes');

      // Enrich nodes with geolocation data (uses smart caching)
      final enrichedNodes = await _enrichWithGeolocation(nodes);
      final withLocation = enrichedNodes.where((n) => n.hasLocation).length;
      print(
          '[PollingService] ${withLocation}/${nodes.length} nodes have geolocation data');

      await database.insertSnapshot(enrichedNodes);
      print('[PollingService] Saved snapshot to database');

      // Log cache stats
      print(
          '[PollingService] Geolocation cache: ${geolocationService.cachedCount} IPs, ${geolocationService.queueSize} in queue');
    } catch (e, stack) {
      print('[PollingService] Error: $e');
      print(stack);
    }
  }

  /// Enrich nodes with geolocation data from IP addresses
  /// Uses smart caching: DB cache -> memory cache -> API (rate limited)
  Future<List<PNode>> _enrichWithGeolocation(List<PNode> nodes) async {
    final enriched = <PNode>[];
    final ipsToLookup = <String>[];

    // First pass: use cached data, queue unknown IPs
    for (final node in nodes) {
      final ip = GeolocationService.extractIp(node.address);

      // Check if we have cached geolocation
      final cached = geolocationService.getCached(ip);
      if (cached != null) {
        enriched.add(node.withLocation(cached));
      } else {
        enriched.add(node);
        ipsToLookup.add(ip);
      }
    }

    // Queue new IPs for gradual lookup
    if (ipsToLookup.isNotEmpty) {
      geolocationService.queueForLookup(ipsToLookup);
    }

    // Process some queued lookups this cycle
    final newLocations = await geolocationService.processQueue();

    // Update nodes that got new geolocation data
    if (newLocations.isNotEmpty) {
      for (var i = 0; i < enriched.length; i++) {
        final ip = GeolocationService.extractIp(enriched[i].address);
        if (newLocations.containsKey(ip)) {
          enriched[i] = enriched[i].withLocation(newLocations[ip]!);
        }
      }
    }

    return enriched;
  }

  Future<void> pollOnce() => _poll();
}
