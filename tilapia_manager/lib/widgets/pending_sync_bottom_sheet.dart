import 'package:flutter/material.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';

class PendingSyncBottomSheet extends StatelessWidget {
  const PendingSyncBottomSheet({
    super.key,
    required this.jobs,
    required this.isSyncInProgress,
    required this.onRefresh,
    required this.onSyncNow,
  });

  final List<PendingScanJob> jobs;
  final bool isSyncInProgress;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onSyncNow;

  String _formatQueuedTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.month}/${date.day}/${date.year} $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Pending Sync Items',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${jobs.length} item${jobs.length > 1 ? 's' : ''}',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: jobs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final job = jobs[index];
                  final typeLabel = job.scanType.toLowerCase() == 'video'
                      ? 'Video scan'
                      : 'Image scan';

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      job.scanType.toLowerCase() == 'video'
                          ? Icons.videocam
                          : Icons.image,
                      color: const Color(0xFF0066CC),
                    ),
                    title: Text(job.pondName),
                    subtitle: Text(
                      '$typeLabel • Queued ${_formatQueuedTime(job.queuedAt)}',
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      await onRefresh();
                    },
                    child: const Text('Refresh'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: isSyncInProgress
                        ? null
                        : () async {
                            Navigator.pop(context);
                            await onSyncNow();
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0066CC),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Sync now'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
