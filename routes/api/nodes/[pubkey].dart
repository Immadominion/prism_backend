import 'package:dart_frog/dart_frog.dart';

Future<Response> onRequest(RequestContext context, String pubkey) async {
  if (context.request.method != HttpMethod.get) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }

  try {
    final database = context.read<dynamic>();

    if (database == null) {
      return Response.json(
        statusCode: 503,
        body: {'error': 'Database not available'},
      );
    }

    final queryParams = context.request.uri.queryParameters;
    final daysParam = queryParams['days'];

    Duration? duration;
    if (daysParam != null) {
      final days = int.tryParse(daysParam);
      if (days != null && days > 0 && days <= 30) {
        duration = Duration(days: days);
      }
    }

    final history = await database.getNodeHistory(pubkey, duration: duration)
        as List<Map<String, dynamic>>;

    if (history.isEmpty) {
      return Response.json(
        statusCode: 404,
        body: {'error': 'Node not found'},
      );
    }

    final uptimeStats =
        await database.getUptimeStats(pubkey) as Map<String, dynamic>;
    final current = history.first;

    final storageCommitted = current['storage_committed'] as int? ?? 0;
    final storageUsed = current['storage_used'] as int? ?? 0;

    final storageEfficiency =
        storageCommitted > 0 ? (storageUsed / storageCommitted * 100) : 0.0;

    // Add uptime score to the response
    final uptimeScore = uptimeStats['uptime_score'] as double? ?? 0.0;

    // Build complete node object with uptime score
    final nodeWithScore = <String, dynamic>{
      ...current,
      'uptime_score': uptimeScore,
    };

    return Response.json(
      body: {
        ...nodeWithScore,
        'uptime_stats': uptimeStats,
        'storage_efficiency': storageEfficiency,
        'history': history,
        'history_count': history.length,
      },
    );
  } catch (e) {
    return Response.json(
      statusCode: 500,
      body: {'error': 'Failed to fetch node details: $e'},
    );
  }
}
