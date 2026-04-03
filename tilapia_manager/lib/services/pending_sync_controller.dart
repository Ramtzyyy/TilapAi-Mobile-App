import 'package:flutter/foundation.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';

class PendingSyncController extends ChangeNotifier {
  bool _isSyncInProgress = false;
  int _pendingCount = 0;

  bool get isSyncInProgress => _isSyncInProgress;
  int get pendingCount => _pendingCount;

  Future<void> refreshCount(String uid) async {
    try {
      _pendingCount = await PendingScanQueue.pendingCount(uid);
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to read pending sync count: $e');
    }
  }

  Future<int> flushPending(String uid) async {
    if (_isSyncInProgress) {
      return 0;
    }

    _isSyncInProgress = true;
    notifyListeners();

    try {
      final synced = await PendingScanQueue.processPending(uid);
      _pendingCount = await PendingScanQueue.pendingCount(uid);
      return synced;
    } catch (e) {
      debugPrint('Pending scan sync skipped: $e');
      rethrow;
    } finally {
      _isSyncInProgress = false;
      notifyListeners();
    }
  }
}
