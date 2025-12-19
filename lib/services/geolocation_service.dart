import 'dart:convert';
import 'package:http/http.dart' as http;

/// Service to lookup IP geolocation using ip-api.com (free, no API key)
/// Rate limit: 45 requests per minute
///
/// Smart caching strategy:
/// 1. Check in-memory cache first (fastest)
/// 2. Check if IP already exists in database (persistent across restarts)
/// 3. Only call API for truly new IPs
/// 4. Spread requests across polling cycles
class GeolocationService {
  static const String _baseUrl = 'http://ip-api.com/json';

  /// Cache to avoid redundant lookups (IP -> location data)
  final Map<String, Map<String, dynamic>> _cache = {};

  /// IPs that we've already looked up (even if lookup failed)
  final Set<String> _lookedUpIps = {};

  /// Timestamps for rate limiting
  final List<DateTime> _requestTimes = [];
  static const int _maxRequestsPerMinute = 40; // Keep buffer from 45 limit

  /// Queue of IPs to lookup (spread across polling cycles)
  final List<String> _lookupQueue = [];

  /// How many lookups to do per polling cycle
  static const int _lookupsPerCycle = 10;

  /// Track if we've already logged rate limit warning this cycle
  bool _rateLimitLogged = false;

  /// Pre-populate cache from database to avoid redundant API calls
  void preloadFromDatabase(List<Map<String, dynamic>> existingNodes) {
    var loaded = 0;
    for (final node in existingNodes) {
      final address = node['address'] as String?;
      if (address == null) continue;

      final ip = extractIp(address);

      // Check if this node already has geolocation data
      final city = node['city'] as String?;
      final country = node['country'] as String?;

      if (city != null && city.isNotEmpty) {
        // Already have geolocation, cache it
        _cache[ip] = {
          'city': city,
          'region': node['region'] ?? '',
          'region_code': node['region_code'] ?? '',
          'country': country ?? '',
          'country_code': node['country_code'] ?? '',
          'latitude': node['latitude'] ?? 0.0,
          'longitude': node['longitude'] ?? 0.0,
          'timezone': node['timezone'] ?? '',
          'isp': node['isp'] ?? '',
          'org': node['org'] ?? '',
        };
        _lookedUpIps.add(ip);
        loaded++;
      }
    }

    if (loaded > 0) {
      print(
          'GeolocationService: Preloaded $loaded cached locations from database');
    }
  }

  /// Queue IPs for gradual lookup (called during polling)
  void queueForLookup(List<String> ips) {
    for (final ip in ips) {
      if (!_cache.containsKey(ip) &&
          !_lookedUpIps.contains(ip) &&
          !_lookupQueue.contains(ip) &&
          !_isPrivateIp(ip)) {
        _lookupQueue.add(ip);
      }
    }

    if (_lookupQueue.isNotEmpty) {
      print('GeolocationService: ${_lookupQueue.length} IPs queued for lookup');
    }
  }

  /// Process a batch of queued lookups (call this each polling cycle)
  Future<Map<String, Map<String, dynamic>>> processQueue() async {
    final results = <String, Map<String, dynamic>>{};
    _rateLimitLogged = false;

    // Take up to _lookupsPerCycle from queue
    final batch = <String>[];
    while (batch.length < _lookupsPerCycle && _lookupQueue.isNotEmpty) {
      batch.add(_lookupQueue.removeAt(0));
    }

    if (batch.isEmpty) return results;

    print(
        'GeolocationService: Processing ${batch.length} lookups (${_lookupQueue.length} remaining in queue)');

    for (final ip in batch) {
      final location = await getLocation(ip);
      if (location != null) {
        results[ip] = location;
      }

      // Small delay between requests to be nice to the API
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    return results;
  }

  /// Get geolocation data for an IP address
  /// Returns null if lookup fails or is rate limited
  Future<Map<String, dynamic>?> getLocation(String ip) async {
    // Skip private IPs
    if (_isPrivateIp(ip)) return null;

    // Check cache first
    if (_cache.containsKey(ip)) {
      return _cache[ip];
    }

    // Already tried this IP (maybe failed)
    if (_lookedUpIps.contains(ip)) {
      return null;
    }

    // Rate limiting check
    final now = DateTime.now();
    _requestTimes.removeWhere(
      (time) => now.difference(time).inSeconds > 60,
    );

    if (_requestTimes.length >= _maxRequestsPerMinute) {
      if (!_rateLimitLogged) {
        print(
            'GeolocationService: Rate limit reached, deferring remaining lookups to next cycle');
        _rateLimitLogged = true;
      }
      // Re-queue this IP for next cycle
      if (!_lookupQueue.contains(ip)) {
        _lookupQueue.add(ip);
      }
      return null;
    }

    try {
      _requestTimes.add(now);
      _lookedUpIps.add(ip); // Mark as attempted

      final response = await http.get(
        Uri.parse('$_baseUrl/$ip?fields=status,message,country,countryCode,'
            'region,regionName,city,lat,lon,timezone,isp,org'),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;

        if (data['status'] == 'success') {
          final location = {
            'city': data['city'] as String? ?? '',
            'region': data['regionName'] as String? ?? '',
            'region_code': data['region'] as String? ?? '',
            'country': data['country'] as String? ?? '',
            'country_code': data['countryCode'] as String? ?? '',
            'latitude': (data['lat'] as num?)?.toDouble() ?? 0.0,
            'longitude': (data['lon'] as num?)?.toDouble() ?? 0.0,
            'timezone': data['timezone'] as String? ?? '',
            'isp': data['isp'] as String? ?? '',
            'org': data['org'] as String? ?? '',
          };

          // Cache the result
          _cache[ip] = location;
          print(
              'GeolocationService: Resolved $ip -> ${location['city']}, ${location['country']} (${location['isp']})');
          return location;
        } else {
          print('GeolocationService: API error for $ip - ${data['message']}');
        }
      } else if (response.statusCode == 429) {
        // API rate limit hit
        print('GeolocationService: API rate limit hit (429), waiting...');
        _rateLimitLogged = true;
        // Re-queue for next cycle
        if (!_lookupQueue.contains(ip)) {
          _lookupQueue.add(ip);
        }
      }
    } catch (e) {
      print('GeolocationService: Network error for $ip - $e');
    }

    return null;
  }

  /// Check if IP is private/local (skip these)
  bool _isPrivateIp(String ip) {
    return ip.startsWith('127.') ||
        ip.startsWith('10.') ||
        ip.startsWith('192.168.') ||
        ip.startsWith('172.16.') ||
        ip.startsWith('172.17.') ||
        ip.startsWith('172.18.') ||
        ip.startsWith('172.19.') ||
        ip.startsWith('172.2') ||
        ip.startsWith('172.3') ||
        ip == 'localhost';
  }

  /// Extract IP from address string (format: "IP:PORT")
  static String extractIp(String address) {
    final parts = address.split(':');
    return parts.isNotEmpty ? parts[0] : address;
  }

  /// Format location as a display string (e.g., "Frankfurt, Germany")
  static String formatLocation(Map<String, dynamic>? location) {
    if (location == null) return 'Unknown';

    final city = location['city'] as String? ?? '';
    final country = location['country'] as String? ?? '';

    if (city.isNotEmpty && country.isNotEmpty) {
      return '$city, $country';
    } else if (country.isNotEmpty) {
      return country;
    } else if (city.isNotEmpty) {
      return city;
    }

    return 'Unknown';
  }

  /// Get cached locations count
  int get cachedCount => _cache.length;

  /// Get queue size
  int get queueSize => _lookupQueue.length;

  /// Get a cached location for an IP (if available)
  Map<String, dynamic>? getCached(String ip) => _cache[ip];

  /// Clear the cache
  void clearCache() {
    _cache.clear();
    _lookedUpIps.clear();
    _lookupQueue.clear();
  }
}
