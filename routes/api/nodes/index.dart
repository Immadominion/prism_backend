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

    final nodes = await database.getLatestSnapshot();

    return Response.json(
      body: {
        'nodes': nodes,
        'count': nodes.length,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      },
    );
  } catch (e) {
    return Response.json(
      statusCode: 500,
      body: {'error': 'Failed to fetch nodes: $e'},
    );
  }
}
