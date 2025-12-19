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

    final distribution = await database.getVersionDistribution();

    return Response.json(
      body: {
        'versions': distribution,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      },
    );
  } catch (e) {
    return Response.json(
      statusCode: 500,
      body: {'error': 'Failed to fetch version distribution: $e'},
    );
  }
}
