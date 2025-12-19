import 'package:dart_frog/dart_frog.dart';

Future<Response> onRequest(RequestContext context) async {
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

    final stats = await database.getNetworkStats() as Map<String, dynamic>;
    
    // Also get version distribution
    final versions = await database.getVersionDistribution() as List<Map<String, dynamic>>;
    final versionMap = <String, int>{};
    for (final v in versions) {
      versionMap[v['version'] as String] = v['count'] as int;
    }
    stats['version_distribution'] = versionMap;

    return Response.json(body: stats);
  } catch (e) {
    return Response.json(
      statusCode: 500,
      body: {'error': 'Failed to fetch stats: $e'},
    );
  }
}
