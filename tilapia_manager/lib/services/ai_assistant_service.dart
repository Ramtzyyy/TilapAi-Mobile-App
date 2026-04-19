import 'package:cloud_functions/cloud_functions.dart';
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

  Future<AiAssistantResult> _callAssistant({
    required String functionName,
    required Map<String, dynamic> payload,
    required String area,
  }) async {
    try {
      final callable = _functions.httpsCallable(functionName);
      final response = await callable.call<Map<String, dynamic>>(payload);
      final data = response.data ?? <String, dynamic>{};
      final text = (data['text'] as String?)?.trim() ?? '';
      if (text.isEmpty) {
        throw Exception('Assistant returned empty text.');
      }

      return AiAssistantResult(
        text: text,
        cached: data['cached'] == true,
      );
    } catch (e, st) {
      AppLogger.error(
        'Assistant call failed',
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
    return _callAssistant(
      functionName: 'explainScanAssistant',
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
    final callable = _functions.httpsCallable('dashboardInsightAssistant');
    await callable.call<Map<String, dynamic>>({
      'pondCount': 0,
      'totalFishCount': 0,
      'pendingSync': 0,
      'pondsNeedingAttention': <String>[],
      'topConcern': 'health-check',
    });
  }

  Future<AiAssistantResult> weeklySummary(
      Map<String, dynamic> metrics) async {
    return _callAssistant(
      functionName: 'weeklyFarmSummaryAssistant',
      payload: metrics,
      area: 'ai.weekly-summary',
    );
  }

  Future<AiAssistantResult> comparePonds({
    required Map<String, dynamic> pondA,
    required Map<String, dynamic> pondB,
  }) async {
    return _callAssistant(
      functionName: 'comparePondsAssistant',
      payload: {'pondA': pondA, 'pondB': pondB},
      area: 'ai.pond-compare',
    );
  }

  Future<AiAssistantResult> dashboardInsight(
      Map<String, dynamic> metrics) async {
    return _callAssistant(
      functionName: 'dashboardInsightAssistant',
      payload: metrics,
      area: 'ai.dashboard-insight',
    );
  }
}