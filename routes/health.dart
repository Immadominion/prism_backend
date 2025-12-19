import 'package:dart_frog/dart_frog.dart';

Response onRequest(RequestContext context) {
  return Response.json(
    body: {
      'status': 'healthy',
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'service': 'Prism API',
    },
  );
}
