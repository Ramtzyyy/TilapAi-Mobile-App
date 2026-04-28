import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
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
  final FirebaseFunctions _functions = FirebaseFunctions.instance;
  static const bool _preferCallable =
    bool.fromEnvironment('AI_PREFER_CALLABLE', defaultValue: true);
  static const bool _allowDirectFallback =
    bool.fromEnvironment('AI_ALLOW_DIRECT_FALLBACK', defaultValue: true);
  static const String _fallbackApiKey =
      'YOUR_GROQ_API_KEY';
  static const String _fallbackModel = 'llama-3.3-70b-versatile';
  static const String _groqBaseUrl =
      'https://api.groq.com/openai/v1/chat/completions';

  Future<AiAssistantResult> _callViaGroqDirect({
    required String systemPrompt,
    required Map<String, dynamic> payload,
    required String area,
  }) async {
    try {
      final response = await http.post(
        Uri.parse(_groqBaseUrl),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_fallbackApiKey',
        },
        body: jsonEncode({
          'model': _fallbackModel,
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

      if (response.statusCode != 200) {
        throw Exception('Groq fallback error: ${response.statusCode}');
      }

      final data = jsonDecode(response.body);
      final text = (data['choices']?[0]?['message']?['content'] as String?)
              ?.trim() ??
          '';
      if (text.isEmpty) {
        throw Exception('Groq fallback returned an empty response.');
      }

      return AiAssistantResult(text: text, cached: false);
    } catch (e, st) {
      AppLogger.error(
        'Groq fallback call failed',
        area: area,
        error: e,
        stackTrace: st,
      );
      rethrow;
    }
  }

  Future<AiAssistantResult> _callAssistant({
    required String operation,
    required String callableName,
    required String systemPrompt,
    required Map<String, dynamic> payload,
    required String area,
  }) async {
    if (!_preferCallable) {
      if (!_allowDirectFallback) {
        throw Exception('AI callable disabled and direct fallback disabled.');
      }
      return _callViaGroqDirect(
        systemPrompt: systemPrompt,
        payload: payload,
        area: '$area.direct-mode',
      );
    }

    try {
      final callable = _functions.httpsCallable(callableName);
      final response = await callable.call<Map<String, dynamic>>(payload);
      final raw = response.data;

      final text = (raw['text'] as String?)?.trim() ?? '';
      final cached = raw['cached'] == true;
      if (text.isEmpty) {
        throw Exception('Assistant returned an empty response.');
      }

      AppLogger.info(
        'AI operation served via callable',
        area: area,
        data: {
          'operation': operation,
          'callable': callableName,
          'cached': cached,
        },
      );

      return AiAssistantResult(text: text, cached: cached);
    } catch (e, st) {
      AppLogger.error(
        'Assistant callable failed',
        area: area,
        error: e,
        stackTrace: st,
      );

      if (!_allowDirectFallback) {
        rethrow;
      }

      AppLogger.warning(
        'AI operation switching to direct fallback',
        area: area,
        data: {
          'operation': operation,
          'callable': callableName,
        },
      );

      return _callViaGroqDirect(
        systemPrompt: systemPrompt,
        payload: payload,
        area: area,
      );
    }
  }

  Future<AiAssistantResult> explainScan({
    required String stage,
    required double confidence,
    required String feedingAdvice,
    required String nextStep,
    String? pondName,
  }) async {
    return _callAssistant(
      operation: 'explain-scan',
      callableName: 'explainScanAssistant',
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
    await _callAssistant(
      operation: 'health-check',
      callableName: 'dashboardInsightAssistant',
      systemPrompt:
          'You are an aquaculture assistant for tilapia farms. '
          'Only use the data provided. Do not invent missing facts. '
          'Return exactly one short sentence suitable for a dashboard '
          'AI Insight card.',
      payload: const {
        'pondCount': 1,
        'totalFishCount': 1,
        'pendingSync': 0,
        'pondsNeedingAttention': [],
        'topConcern': 'health-check',
      },
      area: 'ai.health-check',
    );
  }

  Future<AiAssistantResult> weeklySummary(
      Map<String, dynamic> metrics) async {
    return _callAssistant(
      operation: 'weekly-summary',
      callableName: 'weeklyFarmSummaryAssistant',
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
    return _callAssistant(
      operation: 'pond-compare',
      callableName: 'comparePondsAssistant',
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
    return _callAssistant(
      operation: 'dashboard-insight',
      callableName: 'dashboardInsightAssistant',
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