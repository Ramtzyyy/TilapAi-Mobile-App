import 'package:flutter/foundation.dart';

class PerformanceSnapshot {
  final String source;
  final int framesExtracted;
  final int extractionMs;
  final int inferenceMs;
  final int totalMs;
  final DateTime capturedAt;

  const PerformanceSnapshot({
    required this.source,
    required this.framesExtracted,
    required this.extractionMs,
    required this.inferenceMs,
    required this.totalMs,
    required this.capturedAt,
  });
}

class PerformanceDiagnostics {
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);
  static final ValueNotifier<PerformanceSnapshot?> lastSnapshot =
      ValueNotifier<PerformanceSnapshot?>(null);

  static void setEnabled(bool isEnabled) {
    enabled.value = isEnabled;
  }

  static void record({
    required String source,
    required int framesExtracted,
    required int extractionMs,
    required int inferenceMs,
    required int totalMs,
  }) {
    if (!enabled.value) {
      return;
    }

    lastSnapshot.value = PerformanceSnapshot(
      source: source,
      framesExtracted: framesExtracted,
      extractionMs: extractionMs,
      inferenceMs: inferenceMs,
      totalMs: totalMs,
      capturedAt: DateTime.now(),
    );
  }

  static void clear() {
    lastSnapshot.value = null;
  }
}
