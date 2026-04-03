import 'package:flutter/material.dart';
import 'package:tilapia_manager/services/performance_diagnostics.dart';

class PerformanceDiagnosticsPanel extends StatelessWidget {
  const PerformanceDiagnosticsPanel({
    super.key,
    required this.visible,
    required this.pendingSyncInProgress,
    required this.pendingSyncCount,
  });

  final bool visible;
  final bool pendingSyncInProgress;
  final int pendingSyncCount;

  String _formatDateTime(DateTime date) {
    final hh = date.hour.toString().padLeft(2, '0');
    final mm = date.minute.toString().padLeft(2, '0');
    return '${date.month}/${date.day} $hh:$mm';
  }

  Color _diagnosticStatusColor(int totalMs) {
    if (totalMs <= 1200) return const Color(0xFF2E7D32);
    if (totalMs <= 2400) return const Color(0xFFEF6C00);
    return const Color(0xFFC62828);
  }

  String _diagnosticStatusLabel(int totalMs) {
    if (totalMs <= 1200) return 'Good';
    if (totalMs <= 2400) return 'Fair';
    return 'Slow';
  }

  @override
  Widget build(BuildContext context) {
    if (!visible) {
      return const SizedBox.shrink();
    }

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: ValueListenableBuilder<bool>(
              valueListenable: PerformanceDiagnostics.enabled,
              builder: (context, enabled, _) {
                return OutlinedButton.icon(
                  onPressed: () {
                    PerformanceDiagnostics.setEnabled(!enabled);
                  },
                  icon: Icon(
                    enabled ? Icons.bug_report : Icons.bug_report_outlined,
                    size: 18,
                  ),
                  label: Text(enabled ? 'Diagnostics ON' : 'Diagnostics OFF'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0066CC),
                    side: BorderSide(
                      color: const Color(0xFF0066CC).withOpacity(0.35),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: PerformanceDiagnostics.enabled,
          builder: (context, enabled, _) {
            if (!enabled) {
              return const SizedBox.shrink();
            }

            return ValueListenableBuilder<PerformanceSnapshot?>(
              valueListenable: PerformanceDiagnostics.lastSnapshot,
              builder: (context, snapshot, __) {
                final statusColor = snapshot == null
                    ? const Color(0xFF0066CC)
                    : _diagnosticStatusColor(snapshot.totalMs);

                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F7FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: statusColor.withOpacity(0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Performance Diagnostics',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (snapshot == null)
                        const Text(
                          'No measurements yet. Run an image/video scan to collect timings.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF445566),
                          ),
                        )
                      else ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Status: ${_diagnosticStatusLabel(snapshot.totalMs)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: statusColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Source: ${snapshot.source.toUpperCase()} • Captured: ${_formatDateTime(snapshot.capturedAt)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF445566),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Frames: ${snapshot.framesExtracted} | Extract: ${snapshot.extractionMs}ms | Inference: ${snapshot.inferenceMs}ms | Total: ${snapshot.totalMs}ms',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF223344),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        pendingSyncInProgress
                            ? 'Queue status: syncing...'
                            : 'Queue status: $pendingSyncCount pending',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF445566),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
