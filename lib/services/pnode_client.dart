import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/pnode.dart';

class PNodeClient {
  final List<String> _publicEndpoints = [
    '173.212.203.145:6000',
    '173.212.220.65:6000',
    '161.97.97.41:6000',
    '109.199.96.218:6000',
    '154.38.175.38:6000',
    '194.238.24.96:6000',
    '84.21.171.111:6000',
    '45.84.138.15:6000',
    '194.238.24.86:6000',
  ];

  final Duration timeout;
  final http.Client _client;

  PNodeClient({
    this.timeout = const Duration(seconds: 10),
    http.Client? client,
  }) : _client = client ?? http.Client();

  Future<List<PNode>> fetchAllPNodes() async {
    List<String> errors = [];
    for (final endpoint in _publicEndpoints) {
      try {
        print('[PNodeClient] Trying endpoint: $endpoint');
        final nodes = await _fetchFromEndpoint(endpoint);
        if (nodes.isNotEmpty) {
          print(
              '[PNodeClient] Success! Got ${nodes.length} nodes from $endpoint');
          return nodes;
        }
      } catch (e) {
        errors.add('$endpoint: $e');
        print('[PNodeClient] Failed $endpoint: $e');
        continue;
      }
    }
    throw Exception(
        'Failed to fetch pNodes from all endpoints. Errors: ${errors.join(", ")}');
  }

  Future<List<PNode>> _fetchFromEndpoint(String endpoint) async {
    final uri = Uri.parse('http://$endpoint/rpc');
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'method': 'get-pods-with-stats',
      'params': <dynamic>[],
      'id': 1,
    });

    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: body,
        )
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw Exception(
        'HTTP ${response.statusCode} from $endpoint',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    // Check for non-null error (null means no error in JSON-RPC)
    if (data['error'] != null) {
      throw Exception('RPC error: ${data['error']}');
    }

    final result = data['result'] as Map<String, dynamic>;
    final pods = result['pods'] as List<dynamic>;
    final capturedAt = DateTime.now().toUtc();

    return pods
        .map((pod) => PNode.fromJson(pod as Map<String, dynamic>, capturedAt))
        .where((node) => node.isValid) // Filter out invalid nodes
        .toList();
  }

  void dispose() {
    _client.close();
  }
}
