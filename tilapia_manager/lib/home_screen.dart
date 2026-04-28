import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/pond_management_screen.dart';
import 'package:tilapia_manager/services/ai_assistant_service.dart';
import 'package:tilapia_manager/services/home_dashboard_service.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';
import 'package:tilapia_manager/services/pending_sync_controller.dart';
import 'package:tilapia_manager/services/performance_diagnostics.dart';
import 'package:tilapia_manager/widgets/performance_diagnostics_panel.dart';
import 'package:tilapia_manager/widgets/pending_sync_bottom_sheet.dart';
import 'package:tilapia_manager/widgets/pending_sync_status_banner.dart';
import 'dart:io';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const bool _showDiagnosticsUi =
      kDebugMode &&
      bool.fromEnvironment('ENABLE_DIAGNOSTICS_UI', defaultValue: false);
  bool _runtimeDiagnosticsUiUnlocked = false;

  bool get _canShowDiagnosticsUi =>
      _showDiagnosticsUi || (kDebugMode && _runtimeDiagnosticsUiUnlocked);

  int _selectedIndex = 0;
  final user = FirebaseAuth.instance.currentUser;
  bool _latestScanBackfillStarted = false;

  // Sample data - replace with actual Firebase data later
  double avgSize = 0;
  String feedStage = "No scans";
  String stageNumber = "Tap to view per-pond stages";
  double weeklyGrowth = 0;
  int fishCount = 0;
  int _pondsWithLatestScan = 0;
  final HomeDashboardService _homeDashboardService = HomeDashboardService();
  final PendingSyncController _pendingSyncController = PendingSyncController();
  final AiAssistantService _aiAssistantService = AiAssistantService();
  int _pondsWithStageData = 0;
  bool _hasWeeklyGrowthData = false;
  bool _pondsLoading = true;
  bool _isOfflineState = false;
  String _offlineMessage = '';
  bool _weeklySummaryLoading = false;
  String? _weeklySummaryText;
  String? _weeklySummaryError;
  DateTime? _weeklySummaryUpdatedAt;
  bool _weeklySummaryWasCached = false;
  String? _aiConfigError;
  final Map<String, ImageProvider> _thumbnailProviderCache = {};

  bool get _pendingSyncInProgress => _pendingSyncController.isSyncInProgress;
  int get _pendingSyncCount => _pendingSyncController.pendingCount;

  ImageProvider _getThumbnailProvider(String imageUrl) {
    if (!_thumbnailProviderCache.containsKey(imageUrl) &&
        _thumbnailProviderCache.length >= 200) {
      _thumbnailProviderCache.remove(_thumbnailProviderCache.keys.first);
    }

    return _thumbnailProviderCache.putIfAbsent(imageUrl, () {
      if (imageUrl.startsWith('/')) {
        return ResizeImage(FileImage(File(imageUrl)), width: 144, height: 144);
      }
      return ResizeImage(NetworkImage(imageUrl), width: 144, height: 144);
    });
  }

  @override
  void initState() {
    super.initState();
    _pendingSyncController.addListener(_handlePendingSyncChanged);
    _loadPonds();
    unawaited(_runAiConfigurationHealthCheck());
  }

  @override
  void dispose() {
    _pendingSyncController.removeListener(_handlePendingSyncChanged);
    _pendingSyncController.dispose();
    super.dispose();
  }

  void _handlePendingSyncChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshPendingSyncCount(String uid) async {
    await _pendingSyncController.refreshCount(uid);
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
        return PendingSyncBottomSheet(
          jobs: jobs,
          isSyncInProgress: _pendingSyncInProgress,
          onRefresh: () => _refreshPendingSyncCount(uid),
          onSyncNow: () => _flushPendingScans(uid),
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
      await _homeDashboardService.backfillLatestScanSummaries(uid);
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

      final snapshot = await _homeDashboardService.loadDashboard(uid);

      if (mounted) {
        setState(() {
          fishCount = snapshot.fishCount;
          avgSize = double.parse(snapshot.avgSize.toStringAsFixed(1));
          _pondsWithLatestScan = snapshot.pondsWithLatestScan;
          _pondsWithStageData = snapshot.pondsWithStageData;
          feedStage = snapshot.feedStage;
          stageNumber = snapshot.stageLabel;
          weeklyGrowth = double.parse(snapshot.weeklyGrowth.toStringAsFixed(1));
          _hasWeeklyGrowthData = snapshot.hasWeeklyGrowthData;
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

    try {
      final synced = await _pendingSyncController.flushPending(uid);
      if (synced > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Synced $synced pending scan${synced > 1 ? 's' : ''}.',
            ),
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
    }
  }

  Future<void> _runAiConfigurationHealthCheck() async {
    try {
      await _aiAssistantService.validateConfiguration();
      if (!mounted) return;
      setState(() {
        _aiConfigError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aiConfigError = 'AI setup issue: Check your Groq API key.';
      });
    }
  }

  String _formatSummaryUpdatedAt(DateTime time) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '${time.month}/${time.day} $hh:$mm';
  }

  Future<Map<String, dynamic>> _buildWeeklySummaryMetrics(String uid) async {
    await _refreshPendingSyncCount(uid);
    final ponds = await _homeDashboardService.loadPondsForFeedStages(uid);

    final now = DateTime.now();
    final pondCount = ponds.length;
    final totalFishCount = ponds.fold<int>(
      0,
      (sum, pond) => sum + pond.fishCount,
    );

    final recentScans = <Map<String, dynamic>>[];
    final pondsNotRecentlyScanned = <String>[];

    for (final pond in ponds) {
      final scan = pond.latestScan;
      if (scan == null || scan.scannedAt == null) {
        pondsNotRecentlyScanned.add(pond.name);
        continue;
      }

      final daysSinceScan = now.difference(scan.scannedAt!).inDays;
      if (daysSinceScan >= 10) {
        pondsNotRecentlyScanned.add(pond.name);
      }

      recentScans.add({
        'pondName': pond.name,
        'stage': scan.stage,
        'confidence': scan.confidence,
        'daysSinceScan': daysSinceScan,
      });
    }

    recentScans.sort((a, b) {
      final left = a['daysSinceScan'] as int;
      final right = b['daysSinceScan'] as int;
      return left.compareTo(right);
    });

    final highestFeedCosts = <Map<String, dynamic>>[];
    try {
      final feedSnapshot = await FirebaseFirestore.instance
          .collection('feedHistory')
          .where('uid', isEqualTo: uid)
          .orderBy('date', descending: true)
          .limit(80)
          .get();

      final stageCost = <String, double>{};
      for (final doc in feedSnapshot.docs) {
        final data = doc.data();
        final entries = {
          'Fry Mash':
              _toDouble(data['fryMash']) * _toDouble(data['fryMashPrice']),
          'Booster':
              _toDouble(data['booster']) * _toDouble(data['boosterPrice']),
          'Starter':
              _toDouble(data['starter']) * _toDouble(data['starterPrice']),
          'Grower': _toDouble(data['grower']) * _toDouble(data['growerPrice']),
          'Finisher':
              _toDouble(data['finisher']) * _toDouble(data['finisherPrice']),
        };

        entries.forEach((stage, value) {
          stageCost[stage] = (stageCost[stage] ?? 0) + value;
        });
      }

      final sorted = stageCost.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      for (final entry in sorted.take(5)) {
        highestFeedCosts.add({
          'feedType': entry.key,
          'cost': double.parse(entry.value.toStringAsFixed(2)),
        });
      }
    } catch (_) {
      // Continue without feed-cost insights if this query fails.
    }

    return {
      'pondCount': pondCount,
      'totalFishCount': totalFishCount,
      'recentScans': recentScans.take(8).toList(growable: false),
      'pendingSync': _pendingSyncCount,
      'highestFeedCosts': highestFeedCosts,
      'pondsNotRecentlyScanned': pondsNotRecentlyScanned
          .take(10)
          .toList(growable: false),
    };
  }

  double _toDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value) ?? 0;
    }
    return 0;
  }

  Future<void> _generateWeeklySummary(String uid) async {
    if (_weeklySummaryLoading) {
      return;
    }

    setState(() {
      _weeklySummaryLoading = true;
      _weeklySummaryError = null;
    });

    try {
      final metrics = await _buildWeeklySummaryMetrics(uid);
      final result = await _aiAssistantService.weeklySummary(metrics);

      if (!mounted) {
        return;
      }

      setState(() {
        _weeklySummaryText = result.text;
        _weeklySummaryWasCached = result.cached;
        _weeklySummaryUpdatedAt = DateTime.now();
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _weeklySummaryError = 'Weekly summary unavailable. Try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _weeklySummaryLoading = false;
        });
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
      final pondData = await _homeDashboardService.loadPondsForFeedStages(uid);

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
                                    child:
                                        imageUrl != null && imageUrl.isNotEmpty
                                        ? Image(
                                            image: _getThumbnailProvider(
                                              imageUrl,
                                            ),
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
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
                                          ? const Color(
                                              0xFF00B4D8,
                                            ).withOpacity(0.12)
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
      child: const Icon(Icons.phishing, color: Color(0xFF00B4D8), size: 32),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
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
    String displayName =
        user?.displayName ?? user?.email?.split('@')[0] ?? 'Farmer';

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.topRight,
            colors: [Color(0xFF0066CC), Color(0xFF00B4D8)],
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
                        PerformanceDiagnosticsPanel(
                          visible: _canShowDiagnosticsUi,
                          pendingSyncInProgress: _pendingSyncInProgress,
                          pendingSyncCount: _pendingSyncCount,
                        ),
                        PendingSyncStatusBanner(
                          pendingSyncCount: _pendingSyncCount,
                          pendingSyncInProgress: _pendingSyncInProgress,
                          onTap: () {
                            final uid = FirebaseAuth.instance.currentUser?.uid;
                            if (uid != null) {
                              _showPendingSyncDetails(uid);
                            }
                          },
                          onSyncNow: () {
                            final uid = FirebaseAuth.instance.currentUser?.uid;
                            if (uid != null) {
                              _flushPendingScans(uid);
                            }
                          },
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
                                const Icon(
                                  Icons.wifi_off,
                                  color: Colors.orange,
                                ),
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
                        if (_aiConfigError != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3E0),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.orange.withOpacity(0.45),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.key_off, color: Colors.orange),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _aiConfigError!,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF7A4A00),
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: _runAiConfigurationHealthCheck,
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
                              colors: [Color(0xFF0066CC), Color(0xFF00B4D8)],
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
                                'Use AI to predict tilapia feed stage, approximate size range, and feed plan.',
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
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(
                                    context,
                                    '/analytics',
                                    arguments: {'openFeedCostTools': true},
                                  );
                                },
                                icon: const Icon(
                                  Icons.payments_outlined,
                                  size: 17,
                                ),
                                label: const Text(
                                  'Feed Cost Tools',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: Colors.white.withOpacity(0.7),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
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
                                      builder: (context) =>
                                          const PondManagementScreen(),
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
                  child: Icon(icon, color: iconColor, size: compact ? 22 : 24),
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
