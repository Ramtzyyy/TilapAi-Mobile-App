import 'package:flutter/material.dart';

class PendingSyncStatusBanner extends StatelessWidget {
  const PendingSyncStatusBanner({
    super.key,
    required this.pendingSyncCount,
    required this.pendingSyncInProgress,
    required this.onTap,
    required this.onSyncNow,
  });

  final int pendingSyncCount;
  final bool pendingSyncInProgress;
  final VoidCallback onTap;
  final VoidCallback onSyncNow;

  @override
  Widget build(BuildContext context) {
    if (pendingSyncCount <= 0 && !pendingSyncInProgress) {
      return const SizedBox.shrink();
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFFE8F5E9),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF4CAF50).withOpacity(0.35),
          ),
        ),
        child: Row(
          children: [
            Icon(
              pendingSyncInProgress ? Icons.sync : Icons.cloud_upload,
              color: const Color(0xFF2E7D32),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                pendingSyncInProgress
                    ? 'Syncing pending scans...'
                    : 'Pending sync: $pendingSyncCount',
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF1B5E20),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (!pendingSyncInProgress)
              TextButton(
                onPressed: onSyncNow,
                child: const Text('Sync now'),
              ),
          ],
        ),
      ),
    );
  }
}
