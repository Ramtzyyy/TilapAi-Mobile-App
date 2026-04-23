import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:tilapia_manager/services/app_logger.dart';

class AiAssistantResult {
  const AiAssistantResult({
    required this.text,
    required this.cached,
  });

  final String text;
  final bool cached;
}

class AiAssistantService {
  static const String _apiKey = 'YOUR_GROQ_API_KEY'; // paste your new key
  static const String _model = 'llama-3.3-70b-versatile';
  static const String _baseUrl =
      'https://api.groq.com/openai/v1/chat/completions';

  Future<AiAssistantResult> _callGroq({
    required String systemPrompt,
    required Map<String, dynamic> payload,
    required String area,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_apiKey',
        },
        body: jsonEncode({
          'model': _model,
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {
              'role': 'user',
              'content': jsonEncode(payload),
            },
          ],
          'max_tokens': 700,
          'temperature': 0.4,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final text =
            data['choices'][0]['message']['content'].toString().trim();
        return AiAssistantResult(text: text, cached: false);
      } else {
        throw Exception('Groq error: ${response.statusCode}');
      }
    } catch (e, st) {
      AppLogger.error(
        'Groq call failed',
        area: area,
        error: e,
        stackTrace: st,
      );
      rethrow;
    }
  }

  Future<AiAssistantResult> explainScan({
    required String stage,
    required double confidence,
    required String feedingAdvice,
    required String nextStep,
    String? pondName,
  }) async {
    return _callGroq(
      systemPrompt:
          'You are an aquaculture assistant for tilapia farms. '
          'Only use the data provided. Do not invent missing facts. '
          'Explain scan result in 4 bullets: stage, confidence meaning, '
          'feeding advice, next step. Keep it practical and short.',
      payload: {
        'stage': stage,
        'confidence': confidence,
        'feedingAdvice': feedingAdvice,
        'nextStep': nextStep,
        if (pondName != null && pondName.isNotEmpty) 'pondName': pondName,
      },
      area: 'ai.scan-explain',
    );
  }

  Future<void> validateConfiguration() async {
  final response = await http.post(
    Uri.parse(_baseUrl),
    headers: {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $_apiKey',
    },
    body: jsonEncode({
      'model': _model,
      'messages': [
        {
          'role': 'user',
          'content': 'ping',
        },
      ],
      'max_tokens': 5,
    }),
  );

  if (response.statusCode != 200) {
    throw Exception('Groq configuration invalid: ${response.statusCode}');
  }
}

  Future<AiAssistantResult> weeklySummary(
      Map<String, dynamic> metrics) async {
    return _callGroq(
      systemPrompt:
          'You are an aquaculture assistant for tilapia farms. '
          'Only use the data provided. Do not invent missing facts. '
          'Generate a weekly farm summary that includes: scans completed, '
          'pond progress, highest feed cost, ponds with missing updates, '
          'and near-harvest ponds. End with top 3 next actions. '
          'Keep it practical and short.',
      payload: metrics,
      area: 'ai.weekly-summary',
    );
  }

  Future<AiAssistantResult> comparePonds({
    required Map<String, dynamic> pondA,
    required Map<String, dynamic> pondB,
  }) async {
    return _callGroq(
      systemPrompt:
          'You are an aquaculture assistant for tilapia farms. '
          'Only use the data provided. Do not invent missing facts. '
          'Compare pondA and pondB. Identify which needs attention first '
          'and suggest practical next actions.',
      payload: {'pondA': pondA, 'pondB': pondB},
      area: 'ai.pond-compare',
    );
  }

  Future<AiAssistantResult> dashboardInsight(
      Map<String, dynamic> metrics) async {
    return _callGroq(
      systemPrompt:
          'You are an aquaculture assistant for tilapia farms. '
          'Only use the data provided. Do not invent missing facts. '
          'Return exactly one short sentence suitable for a dashboard '
          'AI Insight card.',
      payload: metrics,
      area: 'ai.dashboard-insight',
    );
  }
}