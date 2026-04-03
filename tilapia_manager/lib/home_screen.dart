import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/pond_management_screen.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';
import 'package:tilapia_manager/services/performance_diagnostics.dart';
import 'package:tilapia_manager/services/scan_repository.dart';
import 'dart:io';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const bool _showDiagnosticsUi =
      kDebugMode && bool.fromEnvironment('ENABLE_DIAGNOSTICS_UI', defaultValue: false);
  bool _runtimeDiagnosticsUiUnlocked = false;

  bool get _canShowDiagnosticsUi =>
      _showDiagnosticsUi || (kDebugMode && _runtimeDiagnosticsUiUnlocked);

  int _selectedIndex = 0;
  final user = FirebaseAuth.instance.currentUser;
  bool _latestScanBackfillStarted = false;

  // Sample data - replace with actual Firebase data later
  double avgSize = 15.2;
  String feedStage = "Grower";
  String stageNumber = "Stage 3";
  double weeklyGrowth = 0;
  int fishCount = 0;
  int _pondsWithLatestScan = 0;
  final ScanRepository _scanRepository = ScanRepository();
  int _pondsWithStageData = 0;
  bool _hasWeeklyGrowthData = false;
  bool _pondsLoading = true;
  bool _isOfflineState = false;
  String _offlineMessage = '';
  bool _pendingSyncInProgress = false;
  int _pendingSyncCount = 0;
  final Map<String, ImageProvider> _thumbnailProviderCache = {};

  ImageProvider _getThumbnailProvider(String imageUrl) {
    if (!_thumbnailProviderCache.containsKey(imageUrl) &&
        _thumbnailProviderCache.length >= 200) {
      _thumbnailProviderCache.remove(_thumbnailProviderCache.keys.first);
    }

    return _thumbnailProviderCache.putIfAbsent(imageUrl, () {
      if (imageUrl.startsWith('/')) {
        return ResizeImage(
          FileImage(File(imageUrl)),
          width: 144,
          height: 144,
        );
      }
      return ResizeImage(
        NetworkImage(imageUrl),
        width: 144,
        height: 144,
      );
    });
  }

  double? _parseNumeric(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  DateTime? _parseDateTime(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }
    if (value is DateTime) {
      return value;
    }
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  Future<double?> _computeWeeklyGrowth(
    String uid,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> pondDocs,
  ) async {
    if (pondDocs.isEmpty) {
      return null;
    }

    final now = DateTime.now();
    final currentWindowStart = now.subtract(const Duration(days: 7));
    final previousWindowStart = now.subtract(const Duration(days: 14));

    double currentTotal = 0;
    int currentCount = 0;
    double previousTotal = 0;
    int previousCount = 0;

    for (final pondDoc in pondDocs) {
      try {
        final scansSnapshot = await runWithRetry(
          () => FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('ponds')
              .doc(pondDoc.id)
              .collection('scans')
              .where(
                'scannedAt',
                isGreaterThanOrEqualTo: Timestamp.fromDate(previousWindowStart),
              )
              .orderBy('scannedAt', descending: true)
              .get(),
        );

        for (final scanDoc in scansSnapshot.docs) {
          final scanData = scanDoc.data();
          final size = _parseNumeric(scanData['size']);
          final scannedAt = _parseDateTime(scanData['scannedAt']);

          if (size == null || scannedAt == null) {
            continue;
          }

          if (scannedAt.isAfter(currentWindowStart) ||
              scannedAt.isAtSameMomentAs(currentWindowStart)) {
            currentTotal += size;
            currentCount++;
          } else {
            previousTotal += size;
            previousCount++;
          }
        }
      } catch (e) {
        debugPrint('Weekly growth computation skipped for pond ${pondDoc.id}: $e');
      }
    }

    if (currentCount == 0 || previousCount == 0) {
      return null;
    }

    final previousAvg = previousTotal / previousCount;
    if (previousAvg <= 0) {
      return null;
    }

    final currentAvg = currentTotal / currentCount;
    return ((currentAvg - previousAvg) / previousAvg) * 100;
  }

  @override
  void initState() {
    super.initState();
    _loadPonds();
  }

  Future<void> _refreshPendingSyncCount(String uid) async {
    try {
      final count = await PendingScanQueue.pendingCount(uid);
      if (mounted) {
        setState(() {
          _pendingSyncCount = count;
        });
      }
    } catch (e) {
      debugPrint('Failed to read pending sync count: $e');
    }
  }

  String _formatQueuedTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.month}/${date.day}/${date.year} $hour:$minute';
  }

  Future<void> _showPendingSyncDetails(String uid) async {
    final jobs = await PendingScanQueue.listPending(uid);
    if (!mounted) return;

    if (jobs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('No pending scans to sync.'),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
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
                          Navigator.pop(ctx);
                          await _refreshPendingSyncCount(uid);
                        },
                        child: const Text('Refresh'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _pendingSyncInProgress
                            ? null
                            : () async {
                                Navigator.pop(ctx);
                                await _flushPendingScans(uid);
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
      },
    );
  }

  Future<void> _backfillLatestScanSummaries() async {
    if (_latestScanBackfillStarted) return;
    _latestScanBackfillStarted = true;

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      unawaited(_refreshPendingSyncCount(uid));
      await _scanRepository.backfillLatestScanSummaries(uid);
    } catch (e) {
      debugPrint('latestScan backfill skipped: $e');
    }
  }

  Future<void> _loadPonds() async {
    if (mounted) {
      setState(() {
        _pondsLoading = true;
      });
    }

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      // One-time migration: populate latestScan for ponds created before denormalization.
      _backfillLatestScanSummaries();

      final snapshot = await runWithRetry(
        () => FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .orderBy('createdAt', descending: false)
            .get(),
      );

      int total = 0;
      double totalSize = 0;
      int latestScanCount = 0;
      final Map<String, int> stageCounts = {};
      final Map<String, int> stageNumbers = {};

      for (final doc in snapshot.docs) {
        final pond = Pond.fromMap(doc.data(), id: doc.id);
        total += pond.fishCount;

        final latestScanData = pond.latestScan;
        if (latestScanData != null) {
          totalSize += latestScanData.size;
          latestScanCount++;

          final rawStage = latestScanData.stage;
          if (rawStage.trim().isNotEmpty) {
            final stage = rawStage.trim();
            stageCounts[stage] = (stageCounts[stage] ?? 0) + 1;

            final parsedStageNumber = latestScanData.stageNumber;
            if (parsedStageNumber > 0) {
              stageNumbers[stage] = parsedStageNumber;
            }
          }
        }
      }

      final computedAvgSize =
          latestScanCount > 0 ? totalSize / latestScanCount : 0.0;
      final computedWeeklyGrowth = await _computeWeeklyGrowth(uid, snapshot.docs);
      String dominantStage = 'No scans';
      int dominantStageCount = 0;

      for (final entry in stageCounts.entries) {
        if (entry.value > dominantStageCount) {
          dominantStage = entry.key;
          dominantStageCount = entry.value;
        }
      }

      final dominantStageNumber = stageNumbers[dominantStage];
      final dominantStageLabel = dominantStageCount > 0
          ? (dominantStageNumber != null
              ? 'Stage $dominantStageNumber • $dominantStageCount pond${dominantStageCount > 1 ? 's' : ''}'
              : '$dominantStageCount pond${dominantStageCount > 1 ? 's' : ''}')
          : 'Tap to view per-pond stages';

      if (mounted) {
        setState(() {
          fishCount = total;
          avgSize = double.parse(computedAvgSize.toStringAsFixed(1));
          _pondsWithLatestScan = latestScanCount;
          _pondsWithStageData = dominantStageCount;
          feedStage = dominantStage;
          stageNumber = dominantStageLabel;
          weeklyGrowth = double.parse((computedWeeklyGrowth ?? 0.0).toStringAsFixed(1));
          _hasWeeklyGrowthData = computedWeeklyGrowth != null;
          _pondsLoading = false;
          _isOfflineState = false;
          _offlineMessage = '';
        });
      }

      unawaited(_flushPendingScans(uid));
    } catch (e) {
      debugPrint('Failed to load ponds: $e');
      if (mounted) {
        setState(() {
          _pondsLoading = false;
          _isOfflineState = isLikelyNetworkError(e);
          _offlineMessage = friendlyFirestoreMessage(
            e,
            fallback: 'Failed to load pond data. Please try again.',
          );
        });
      }
    }
  }

  Future<void> _flushPendingScans(String uid) async {
    if (_pendingSyncInProgress) return;
    if (mounted) {
      setState(() {
        _pendingSyncInProgress = true;
      });
    } else {
      _pendingSyncInProgress = true;
    }

    try {
      final synced = await PendingScanQueue.processPending(uid);
      await _refreshPendingSyncCount(uid);
      if (synced > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Synced $synced pending scan${synced > 1 ? 's' : ''}.'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Pending scan sync skipped: $e');
    } finally {
      if (mounted) {
        setState(() {
          _pendingSyncInProgress = false;
        });
      } else {
        _pendingSyncInProgress = false;
      }
    }
  }

  Future<void> _showPondFeedStages() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final pondsSnapshot = await runWithRetry(
        () => FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .orderBy('name')
            .get(),
      );

      // Read denormalized latest scan data from each pond doc.
      final List<Pond> pondData = [];
      for (final pondDoc in pondsSnapshot.docs) {
        pondData.add(Pond.fromMap(pondDoc.data(), id: pondDoc.id));
      }

      for (final pond in pondData.take(6)) {
        final scan = pond.latestScan;
        final imageUrl = scan?.imageUrl;
        if (imageUrl == null || imageUrl.isEmpty) {
          continue;
        }
        unawaited(precacheImage(_getThumbnailProvider(imageUrl), context));
      }

      if (!mounted) return;
      Navigator.pop(context); // dismiss loading

      if (pondData.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('No ponds found. Please add a pond first.'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        return;
      }

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          return DraggableScrollableSheet(
            initialChildSize: 0.7,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder: (_, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Feed Stage per Pond',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: pondData.length,
                        itemBuilder: (context, index) {
                          final pond = pondData[index];
                          final scan = pond.latestScan;
                          final stage = scan?.stage ?? 'No scan yet';
                          final imageUrl = scan?.imageUrl;
                          final scannedAt = scan?.scannedAt;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.06),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                              border: Border.all(
                                color: Colors.grey.withOpacity(0.12),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  // Photo or placeholder
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: imageUrl != null && imageUrl.isNotEmpty
                                      ? Image(
                                        image: _getThumbnailProvider(imageUrl),
                                        width: 72,
                                        height: 72,
                                        fit: BoxFit.cover,
                                        filterQuality: FilterQuality.low,
                                        errorBuilder: (_, __, ___) =>
                                          _buildPhotoPlaceholder(),
                                        )
                                        : _buildPhotoPlaceholder(),
                                  ),
                                  const SizedBox(width: 14),
                                  // Pond info
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pond.name,
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF1A1A1A),
                                          ),
                                        ),
                                        if (scannedAt != null)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              'Scanned: ${_formatDate(scannedAt)}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey[400],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  // Feed stage badge
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scan != null
                                          ? const Color(0xFF00B4D8).withOpacity(0.12)
                                          : Colors.grey.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      stage,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: scan != null
                                            ? const Color(0xFF00B4D8)
                                            : Colors.grey,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // dismiss loading
        debugPrint('Error loading pond feed stages: $e');
        final message = friendlyFirestoreMessage(
          e,
          fallback: 'Unable to load pond feed stages right now.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: _showPondFeedStages,
            ),
          ),
        );
      }
    }
  }

  Widget _buildPhotoPlaceholder() {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: const Color(0xFFE0F7FA),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.phishing,
        color: Color(0xFF00B4D8),
        size: 32,
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
  }

  String _formatDateTime(DateTime date) {
    final hh = date.hour.toString().padLeft(2, '0');
    final mm = date.minute.toString().padLeft(2, '0');
    return '${date.month}/${date.day} $hh:$mm';
  }

  Color _diagnosticStatusColor(int totalMs) {
    if (totalMs <= 1200) return const Color(0xFF2E7D32); // Good
    if (totalMs <= 2400) return const Color(0xFFEF6C00); // Fair
    return const Color(0xFFC62828); // Slow
  }

  String _diagnosticStatusLabel(int totalMs) {
    if (totalMs <= 1200) return 'Good';
    if (totalMs <= 2400) return 'Fair';
    return 'Slow';
  }

  void _toggleDiagnosticsRuntimeUnlock() {
    if (!kDebugMode) {
      return;
    }

    setState(() {
      _runtimeDiagnosticsUiUnlocked = !_runtimeDiagnosticsUiUnlocked;
    });

    if (!_runtimeDiagnosticsUiUnlocked) {
      PerformanceDiagnostics.setEnabled(false);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _runtimeDiagnosticsUiUnlocked
              ? 'Diagnostics controls unlocked.'
              : 'Diagnostics controls hidden.',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _onNavBarTap(int index) {
    setState(() {
      _selectedIndex = index;
    });
    
    // Navigate based on selection
    switch (index) {
      case 0:
        // Already on Home
        break;
      case 1:
        Navigator.pushNamed(context, '/scan');
        break;
      case 2:
        Navigator.pushNamed(context, '/analytics');
        break;
      case 3:
        Navigator.pushNamed(context, '/profile');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    String displayName = user?.displayName ?? user?.email?.split('@')[0] ?? 'Farmer';
    
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.topRight,
            colors: [
              Color(0xFF0066CC),
              Color(0xFF00B4D8),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Header Section
              Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onLongPress: _toggleDiagnosticsRuntimeUnlock,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        width: double.infinity,
                        height: 92,
                        child: OverflowBox(
                          alignment: Alignment.center,
                          minHeight: 92,
                          maxHeight: 190,
                          child: Image.asset(
                            'assets/logo_1.png',
                            height: 170,
                            fit: BoxFit.contain,
                            alignment: Alignment.center,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Welcome back, $displayName!',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),

              // Main Content Area
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30),
                      topRight: Radius.circular(30),
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        if (_canShowDiagnosticsUi) ...[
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
                                    label: Text(
                                      enabled ? 'Diagnostics ON' : 'Diagnostics OFF',
                                    ),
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
                                          _pendingSyncInProgress
                                              ? 'Queue status: syncing...'
                                              : 'Queue status: $_pendingSyncCount pending',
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
                        if (_pendingSyncCount > 0 || _pendingSyncInProgress)
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              final uid = FirebaseAuth.instance.currentUser?.uid;
                              if (uid != null) {
                                _showPendingSyncDetails(uid);
                              }
                            },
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
                                  _pendingSyncInProgress
                                      ? Icons.sync
                                      : Icons.cloud_upload,
                                  color: const Color(0xFF2E7D32),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _pendingSyncInProgress
                                        ? 'Syncing pending scans...'
                                        : 'Pending sync: $_pendingSyncCount',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF1B5E20),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (!_pendingSyncInProgress)
                                  TextButton(
                                    onPressed: () {
                                      final uid = FirebaseAuth.instance.currentUser?.uid;
                                      if (uid != null) {
                                        _flushPendingScans(uid);
                                      }
                                    },
                                    child: const Text('Sync now'),
                                  ),
                              ],
                            ),
                            ),
                          ),
                        if (_isOfflineState)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3E0),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.orange.withOpacity(0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.wifi_off, color: Colors.orange),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _offlineMessage,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF7A4A00),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: _loadPonds,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        // Scan Your Fish Card
                        Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFF0066CC),
                                Color(0xFF00B4D8),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0066CC).withOpacity(0.3),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Scan Your Fish',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Use AI to predict growth stage, approximate\nsize range, and feed plan',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 20),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(context, '/scan');
                                },
                                icon: const Icon(Icons.camera_alt, size: 22),
                                label: const Text(
                                  'Scan Now',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFF6B35),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 32,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 0,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Stats Grid
                        Row(
                          children: [
                            // Average Size Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.straighten,
                                iconColor: const Color(0xFF0066CC),
                                iconBgColor: const Color(0xFFE3F2FD),
                                value: _pondsWithLatestScan > 0
                                    ? '${avgSize.toStringAsFixed(1)} cm'
                                    : 'No data',
                                label: 'Avg. Stage Size',
                                trend: _pondsWithLatestScan > 0
                                    ? 'Live'
                                    : 'Scan fish',
                                trendColor: const Color(0xFF0066CC),
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Feed Stage Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.dining,
                                iconColor: const Color(0xFF00B4D8),
                                iconBgColor: const Color(0xFFE0F7FA),
                                value: feedStage,
                                label: stageNumber,
                                trend: _pondsWithStageData > 0
                                    ? 'Live'
                                    : 'Scan fish',
                                trendColor: const Color(0xFF00B4D8),
                                onTap: () => _showPondFeedStages(),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        Row(
                          children: [
                            // Weekly Growth Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.trending_up,
                                iconColor: const Color(0xFF4CAF50),
                                iconBgColor: const Color(0xFFE8F5E9),
                                value: _hasWeeklyGrowthData
                                    ? '${weeklyGrowth.toStringAsFixed(1)}%'
                                    : 'No data',
                                label: 'Growth Rate',
                                trend: _hasWeeklyGrowthData
                                    ? '7d vs prior 7d'
                                    : 'Need history',
                                trendColor: const Color(0xFF4CAF50),
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Fish Count Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.water,
                                iconColor: const Color(0xFFFF6B35),
                                iconBgColor: const Color(0xFFFFF3E0),
                                value: 'Pond Management',
                                label: 'System',
                                compact: true,
                                trend: null,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const PondManagementScreen(),
                                    ),
                                  ).then((_) => _loadPonds());
                                },
                              ),
                            ),
                          ],
                        ),


                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: _onNavBarTap,
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.white,
          selectedItemColor: const Color(0xFF0066CC),
          unselectedItemColor: Colors.grey,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 12,
          ),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.camera_alt_outlined),
              activeIcon: Icon(Icons.camera_alt),
              label: 'Scan',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_outlined),
              activeIcon: Icon(Icons.bar_chart),
              label: 'Analytics',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String value,
    required String label,
    String? subtitle,
    String? trend,
    bool? trendPositive,
    Color? trendColor,
    bool compact = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
      padding: EdgeInsets.all(compact ? 16 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: EdgeInsets.all(compact ? 8 : 10),
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: compact ? 22 : 24,
                ),
              ),
              if (trend != null) const SizedBox(width: 8),
              if (trend != null)
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: trendPositive == true
                            ? const Color(0xFFE8F5E9)
                            : trendColor != null
                                ? Colors.red.withOpacity(0.1)
                                : Colors.grey.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (trendPositive != null)
                            Icon(
                              trendPositive
                                  ? Icons.arrow_upward
                                  : Icons.arrow_downward,
                              size: 12,
                              color: trendPositive
                                  ? const Color(0xFF4CAF50)
                                  : Colors.red,
                            ),
                          if (trendPositive != null) const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              trend,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: trendPositive == true
                                    ? const Color(0xFF4CAF50)
                                    : trendColor ?? Colors.red,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: compact ? 12 : 16),
          Text(
            value,
            maxLines: compact ? 2 : null,
            overflow: compact ? TextOverflow.ellipsis : TextOverflow.visible,
            style: TextStyle(
              fontSize: compact ? 18 : 24,
              fontWeight: FontWeight.bold,
              color: const Color(0xFF1A1A1A),
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.grey,
              ),
            ),
          ],
        ],
      ),
    ),
    );
  }
}