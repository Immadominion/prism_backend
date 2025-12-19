class PNode {
  final String pubkey;
  final String address;
  final bool isPublic;
  final int storageCommitted;
  final int storageUsed;
  final double storageUsagePercent;
  final int uptime;
  final int lastSeenTimestamp;
  final String version;
  final int rpcPort;
  final DateTime capturedAt;

  // Geolocation fields
  final String? city;
  final String? region;
  final String? regionCode;
  final String? country;
  final String? countryCode;
  final double? latitude;
  final double? longitude;
  final String? timezone;
  final String? isp;
  final String? org;

  PNode({
    required this.pubkey,
    required this.address,
    required this.isPublic,
    required this.storageCommitted,
    required this.storageUsed,
    required this.storageUsagePercent,
    required this.uptime,
    required this.lastSeenTimestamp,
    required this.version,
    required this.rpcPort,
    required this.capturedAt,
    this.city,
    this.region,
    this.regionCode,
    this.country,
    this.countryCode,
    this.latitude,
    this.longitude,
    this.timezone,
    this.isp,
    this.org,
  });

  factory PNode.fromJson(Map<String, dynamic> json, DateTime capturedAt) {
    return PNode(
      pubkey: json['pubkey'] as String? ?? '',
      address: json['address'] as String? ?? '',
      isPublic: json['is_public'] as bool? ?? false,
      storageCommitted: json['storage_committed'] as int? ?? 0,
      storageUsed: json['storage_used'] as int? ?? 0,
      storageUsagePercent:
          (json['storage_usage_percent'] as num?)?.toDouble() ?? 0.0,
      uptime: json['uptime'] as int? ?? 0,
      lastSeenTimestamp: json['last_seen_timestamp'] as int? ?? 0,
      version: json['version'] as String? ?? 'unknown',
      rpcPort: json['rpc_port'] as int? ?? 6000,
      capturedAt: capturedAt,
      city: json['city'] as String?,
      region: json['region'] as String?,
      regionCode: json['region_code'] as String?,
      country: json['country'] as String?,
      countryCode: json['country_code'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      timezone: json['timezone'] as String?,
      isp: json['isp'] as String?,
      org: json['org'] as String?,
    );
  }

  /// Create a copy with geolocation data added
  PNode withLocation(Map<String, dynamic> location) {
    return PNode(
      pubkey: pubkey,
      address: address,
      isPublic: isPublic,
      storageCommitted: storageCommitted,
      storageUsed: storageUsed,
      storageUsagePercent: storageUsagePercent,
      uptime: uptime,
      lastSeenTimestamp: lastSeenTimestamp,
      version: version,
      rpcPort: rpcPort,
      capturedAt: capturedAt,
      city: location['city'] as String?,
      region: location['region'] as String?,
      regionCode: location['region_code'] as String?,
      country: location['country'] as String?,
      countryCode: location['country_code'] as String?,
      latitude: (location['latitude'] as num?)?.toDouble(),
      longitude: (location['longitude'] as num?)?.toDouble(),
      timezone: location['timezone'] as String?,
      isp: location['isp'] as String?,
      org: location['org'] as String?,
    );
  }

  /// Returns true if this node has valid required data
  bool get isValid => pubkey.isNotEmpty && address.isNotEmpty;

  /// Returns formatted location string (e.g., "Frankfurt, Germany")
  String get locationDisplay {
    if (city != null &&
        city!.isNotEmpty &&
        country != null &&
        country!.isNotEmpty) {
      return '$city, $country';
    } else if (country != null && country!.isNotEmpty) {
      return country!;
    } else if (city != null && city!.isNotEmpty) {
      return city!;
    }
    return 'Unknown';
  }

  /// Check if geolocation data is available
  bool get hasLocation => city != null || country != null;

  Map<String, dynamic> toJson() {
    return {
      'pubkey': pubkey,
      'address': address,
      'is_public': isPublic,
      'storage_committed': storageCommitted,
      'storage_used': storageUsed,
      'storage_usage_percent': storageUsagePercent,
      'uptime': uptime,
      'last_seen_timestamp': lastSeenTimestamp,
      'version': version,
      'rpc_port': rpcPort,
      'captured_at': capturedAt.toIso8601String(),
      'city': city,
      'region': region,
      'region_code': regionCode,
      'country': country,
      'country_code': countryCode,
      'latitude': latitude,
      'longitude': longitude,
      'timezone': timezone,
      'isp': isp,
      'org': org,
      'location_display': locationDisplay,
    };
  }

  double get storageEfficiency {
    if (storageCommitted == 0) return 0.0;
    return (storageUsed / storageCommitted) * 100;
  }

  Duration get uptimeDuration => Duration(seconds: uptime);

  DateTime get lastSeenDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastSeenTimestamp * 1000);
}
