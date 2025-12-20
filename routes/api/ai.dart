import 'dart:convert';
import 'dart:io';
import 'package:dart_frog/dart_frog.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:anthropic_sdk_dart/anthropic_sdk_dart.dart';
import 'package:dotenv/dotenv.dart';

final DotEnv _env = DotEnv(includePlatformEnvironment: true);
bool _envLoaded = false;

String _getEnv(String key) {
  final platformValue = Platform.environment[key];
  if (platformValue != null && platformValue.isNotEmpty) {
    return platformValue;
  }

  if (!_envLoaded) {
    try {
      _env.load();
    } catch (_) {
      // .env might not exist in production which is fine.
    }
    _envLoaded = true;
  }

  return _env[key] ?? '';
}

Future<Response> onRequest(RequestContext context) async {
  // Get API keys from environment (loaded by middleware from .env)
  final claudeApiKey = _getEnv('CLAUDE_API_KEY');
  final geminiApiKey = _getEnv('GEMINI_API_KEY');

  // Enable CORS
  if (context.request.method == HttpMethod.options) {
    return Response(
      statusCode: 200,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
      },
    );
  }

  // Only allow POST requests
  if (context.request.method != HttpMethod.post) {
    return Response(
      statusCode: 405,
      headers: {'Access-Control-Allow-Origin': '*'},
      body: jsonEncode({'error': 'Method not allowed'}),
    );
  }

  try {
    final body = await context.request.body();
    final data = jsonDecode(body) as Map<String, dynamic>;

    final query = data['query'] as String?;
    final context_data = data['context'] as String?;

    print('[AI Backend] Request received - Query: $query');
    print('[AI Backend] Claude key present: ${claudeApiKey.isNotEmpty}');
    print('[AI Backend] Gemini key present: ${geminiApiKey.isNotEmpty}');

    if (query == null || context_data == null) {
      return Response(
        statusCode: 400,
        headers: {'Access-Control-Allow-Origin': '*'},
        body: jsonEncode({'error': 'Missing query or context'}),
      );
    }

    final prompt = '''
You are Orbit AI, an assistant for the Xandeum pNode analytics dashboard.

You help users understand the Xandeum network by providing insights, comparisons, and analysis.

RULES:
1. Provide responses in EXACTLY 2 concise paragraphs (3 max if absolutely necessary)
2. Each paragraph should be 2-3 sentences maximum
3. Offer insights, trends, and comparisons from the data
4. Interpret patterns and suggest implications, but NEVER invent statistics or numbers
5. If asked about unrelated topics, politely redirect (1 sentence only)
6. Be direct and avoid unnecessary pleasantries or filler words
7. Use natural, conversational language while being professional and concise

CURRENT NETWORK DATA:
$context_data

USER QUESTION: $query

Provide a brief, insightful response (2 paragraphs max):''';

    // Try Claude first
    if (claudeApiKey.isNotEmpty) {
      try {
        print('[AI Backend] Trying Claude...');
        final client = AnthropicClient(apiKey: claudeApiKey);
        final response = await client.createMessage(
          request: CreateMessageRequest(
            model: const Model.model(Models.claude35Haiku20241022),
            maxTokens: 500,
            messages: [
              Message(
                role: MessageRole.user,
                content: MessageContent.text(prompt),
              ),
            ],
          ),
        );

        final text = response.content.text ?? '';
        print('[AI Backend] Claude response received: ${text.length} chars');
        if (text.isNotEmpty) {
          return Response(
            statusCode: 200,
            headers: {'Access-Control-Allow-Origin': '*'},
            body: jsonEncode({'response': text.trim()}),
          );
        }
      } catch (e) {
        print('[AI Backend] Claude error: $e');
        // Fall through to Gemini
      }
    }

    // Fallback to Gemini
    if (geminiApiKey.isNotEmpty) {
      try {
        print('[AI Backend] Trying Gemini...');
        final model = GenerativeModel(
          model: 'gemini-2.5-flash',
          apiKey: geminiApiKey,
          generationConfig: GenerationConfig(
            maxOutputTokens: 600,
            temperature: 0.4,
          ),
        );

        final response = await model.generateContent([Content.text(prompt)]);
        final text = response.text ?? '';

        print('[AI Backend] Gemini response received: ${text.length} chars');
        if (text.isNotEmpty) {
          return Response(
            statusCode: 200,
            headers: {'Access-Control-Allow-Origin': '*'},
            body: jsonEncode({'response': text.trim()}),
          );
        }
      } catch (e) {
        print('[AI Backend] Gemini error: $e');
        if (e.toString().contains('429') ||
            e.toString().contains('quota')) {
          return Response(
            statusCode: 429,
            headers: {'Access-Control-Allow-Origin': '*'},
            body: jsonEncode({
              'error':
                  'AI service temporarily unavailable due to rate limits. Please try again in a minute.'
            }),
          );
        }
      }
    }

    print('[AI Backend] No API keys available or all failed');
    return Response(
      statusCode: 503,
      headers: {'Access-Control-Allow-Origin': '*'},
      body: jsonEncode({
        'error': 'AI service temporarily unavailable. Please try again later.'
      }),
    );
  } catch (e) {
    print('[AI Backend] Error: $e');
    return Response(
      statusCode: 500,
      headers: {'Access-Control-Allow-Origin': '*'},
      body: jsonEncode({'error': 'Internal server error: $e'}),
    );
  }
}

