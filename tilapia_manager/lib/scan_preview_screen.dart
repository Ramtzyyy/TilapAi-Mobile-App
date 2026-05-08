import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:tilapia_manager/services/ai_assistant_service.dart';
import 'package:tilapia_manager/services/tilapia_detector.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';
import 'package:tilapia_manager/services/performance_diagnostics.dart';
import 'package:tilapia_manager/services/scan_repository.dart';
import 'package:image/image.dart' as img;

class ScanPreviewScreen extends StatefulWidget {
  final String imagePath;
  final bool isSampling;
  final String? samplingPondId;
  final String? samplingPondName;
  final String? samplingSessionId;
  final int samplingTargetCount;

  const ScanPreviewScreen({
    super.key,
    required this.imagePath,
    this.isSampling = false,
    this.samplingPondId,
    this.samplingPondName,
    this.samplingSessionId,
    this.samplingTargetCount = 10,
  });

  @override
  State<ScanPreviewScreen> createState() => _ScanPreviewScreenState();
}

class _ScanPreviewScreenState extends State<ScanPreviewScreen> {
  static const double _veryLowConfidenceUnknownThreshold = 70.0;

  bool _isAnalyzing = false;
  bool _showResults = false;
  bool _hasError = false;
  bool _isLowConfidence = false;
  bool _isUnknownNonTilapia = false;
  bool _isAiExplanationLoading = false;
  bool _aiExplanationWasCached = false;
  bool _savedOffline = false;
  String _errorMessage = '';
  String? _aiExplanationText;
  String? _aiExplanationError;

  // AI Results from TFLite model
  Map<String, dynamic> _analysisResults = {};

  // TFLite detector instance
  final TilapiaDetector _detector = TilapiaDetector();
  final ScanRepository _scanRepository = ScanRepository();
  final AiAssistantService _aiAssistantService = AiAssistantService();
  String? _previewImagePath;

  int _previewCacheWidth(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final target = (mediaQuery.size.width * mediaQuery.devicePixelRatio)
        .round();
    return target.clamp(720, 1600);
  }

  int _previewCacheHeight(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final target = (mediaQuery.size.height * mediaQuery.devicePixelRatio * 0.45)
        .round();
    return target.clamp(720, 1600);
  }

  @override
  void initState() {
    super.initState();
    _preparePreviewImage();
    // Auto-analyze after loading the model
    _initializeAndAnalyze();
  }

  @override
  void dispose() {
    _detector.dispose();
    final path = _previewImagePath;
    if (path != null && path != widget.imagePath) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _preparePreviewImage() async {
    try {
      final sourceFile = File(widget.imagePath);
      final bytes = await sourceFile.readAsBytes();
      img.Image? decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return;
      }

      decoded = img.bakeOrientation(decoded);

      // Keep preview pixels bounded to reduce rendering decode pressure.
      const int maxLongEdge = 1400;
      final int sourceLongEdge = decoded.width > decoded.height
          ? decoded.width
          : decoded.height;

      img.Image previewImage = decoded;
      if (sourceLongEdge > maxLongEdge) {
        final double scale = maxLongEdge / sourceLongEdge;
        previewImage = img.copyResize(
          decoded,
          width: (decoded.width * scale).round(),
          height: (decoded.height * scale).round(),
          interpolation: img.Interpolation.linear,
        );
      }

      final Uint8List encoded = Uint8List.fromList(
        img.encodeJpg(previewImage, quality: 78),
      );
      final tempDir = await getTemporaryDirectory();
      final previewFile = File(
        '${tempDir.path}/scan_preview_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await previewFile.writeAsBytes(encoded, flush: true);

      if (!mounted) {
        return;
      }

      setState(() {
        _previewImagePath = previewFile.path;
      });
    } catch (e) {
      debugPrint('Preview thumbnail generation failed: $e');
    }
  }

  Future<void> _initializeAndAnalyze() async {
    final totalStopwatch = Stopwatch()..start();
    final inferenceStopwatch = Stopwatch();

    setState(() {
      _isAnalyzing = true;
      _hasError = false;
      _isLowConfidence = false;
      _isUnknownNonTilapia = false;
      _showResults = false;
      _isAiExplanationLoading = false;
      _aiExplanationText = null;
      _aiExplanationError = null;
      _aiExplanationWasCached = false;
      _savedOffline = false;
    });

    try {
      // Load the TFLite model
      await _detector.loadModel();

      // Run inference on the captured image
      inferenceStopwatch.start();
      final results = await _detector.detectFish(widget.imagePath);
      inferenceStopwatch.stop();
      totalStopwatch.stop();

      PerformanceDiagnostics.record(
        source: 'image',
        framesExtracted: 1,
        extractionMs: 0,
        inferenceMs: inferenceStopwatch.elapsedMilliseconds,
        totalMs: totalStopwatch.elapsedMilliseconds,
      );

      if (results['isLowConfidence'] == true) {
        final reason = (results['uncertaintyReason'] ?? '').toString().trim();
        final isVeryLowConfidence = _isVeryLowConfidenceResult(results);
        final isExplicitUnknown = _isExplicitUnknownResult(results);
        final unknownOrNonTilapia = isExplicitUnknown;
        setState(() {
          _isAnalyzing = false;
          _isLowConfidence = true;
          _isUnknownNonTilapia = unknownOrNonTilapia;
          _analysisResults = {
            ...results,
            'isLowConfidence': true,
            'uncertaintyReason': reason.isEmpty
                ? (unknownOrNonTilapia
                      ? 'explicit_non_tilapia_class_detected'
                      : 'very_low_confidence_uncertain')
                : reason,
          };
        });
        return;
      }

      setState(() {
        _analysisResults = results;
        _isAnalyzing = false;
        _isLowConfidence = false;
        _isUnknownNonTilapia = false;
        _showResults = true;
      });

      unawaited(_generateAiExplanation());
    } catch (e) {
      debugPrint('Error analyzing image: $e');
      setState(() {
        _isAnalyzing = false;
        _hasError = true;
        _errorMessage = 'Failed to analyze image. Please try again.';
      });

      // Show error message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Analysis failed: ${e.toString()}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  bool _isVeryLowConfidenceResult(Map<String, dynamic> results) {
    final confidence = (results['confidence'] as num?)?.toDouble() ?? 0;
    return confidence < _veryLowConfidenceUnknownThreshold;
  }

  bool _isExplicitUnknownResult(Map<String, dynamic> results) {
    final reason = (results['uncertaintyReason'] ?? '').toString();
    return reason == 'explicit_non_tilapia_class_detected';
  }

  Future<void> _analyzeImage() async {
    // Rerun analysis (used for retry)
    await _initializeAndAnalyze();
  }

  String _buildFeedingAdvice() {
    final feedType = (_analysisResults['feedType'] ?? '').toString().trim();
    final frequency = (_analysisResults['feedFrequency'] ?? '')
        .toString()
        .trim();

    final List<String> segments = [];
    if (feedType.isNotEmpty) {
      segments.add(feedType);
    }
    if (frequency.isNotEmpty) {
      segments.add(frequency);
    }

    return segments.isEmpty
        ? 'Follow the current feed plan and monitor fish behavior daily.'
        : segments.join(' | ');
  }

  String _buildNextStep() {
    final nextStage = (_analysisResults['nextStage'] ?? '').toString().trim();
    final daysValue = (_analysisResults['daysToNextStage'] as num?)?.toInt();

    if (nextStage.isNotEmpty && daysValue != null && daysValue > 0) {
      return 'Target transition to $nextStage in about $daysValue days while monitoring growth consistency.';
    }
    if (nextStage.isNotEmpty) {
      return 'Prepare for the next stage: $nextStage.';
    }
    return 'Continue monitoring growth and repeat scan later this week.';
  }

  String _buildModelBasedExplanation({bool aiUnavailable = false}) {
    final stage = (_analysisResults['stage'] ?? 'Unknown').toString().trim();
    final confidence =
        (_analysisResults['confidence'] as num?)?.toDouble() ?? 0;
    final feedType = (_analysisResults['feedType'] ?? '').toString().trim();
    final frequency = (_analysisResults['feedFrequency'] ?? '')
        .toString()
        .trim();
    final sizeRange = (_analysisResults['sizeRangeCm'] ?? '').toString().trim();
    final weightRange = (_analysisResults['weightRangeG'] ?? '')
        .toString()
        .trim();
    final nextStage = (_analysisResults['nextStage'] ?? '').toString().trim();
    final daysToNext = (_analysisResults['daysToNextStage'] as num?)?.toInt();
    final recs =
        (_analysisResults['recommendations'] as List?)
            ?.whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];

    final lines = <String>[];
    if (aiUnavailable) {
      lines.add(
        'AI service is currently unavailable. Showing model-based guidance.',
      );
      lines.add('');
    }

    lines.add('Here are key points from your scan result:');
    lines.add(
      '- Predicted stage: $stage (${confidence.toStringAsFixed(1)}% confidence).',
    );
    if (sizeRange.isNotEmpty || weightRange.isNotEmpty) {
      lines.add(
        '- Estimated range: ${sizeRange.isEmpty ? 'N/A' : sizeRange} and ${weightRange.isEmpty ? 'N/A' : weightRange}.',
      );
    }
    if (feedType.isNotEmpty || frequency.isNotEmpty) {
      lines.add(
        '- Feed recommendation: ${feedType.isEmpty ? 'N/A' : feedType}; frequency ${frequency.isEmpty ? 'N/A' : frequency}.',
      );
    }
    if (nextStage.isNotEmpty && daysToNext != null && daysToNext > 0) {
      lines.add(
        '- Transition target: move to $nextStage in about $daysToNext days if growth stays consistent.',
      );
    }
    if (confidence < 70) {
      lines.add(
        '- Confidence is moderate; run another scan with better lighting and a clearer fish view to confirm.',
      );
    }
    if (recs.isNotEmpty) {
      for (final rec in recs.take(2)) {
        lines.add('- $rec');
      }
    }

    return lines.join('\n');
  }

  Future<void> _generateAiExplanation() async {
    if (_analysisResults.isEmpty) {
      return;
    }

    setState(() {
      _isAiExplanationLoading = true;
      _aiExplanationError = null;
      _aiExplanationWasCached = false;
    });

    try {
      final result = await _aiAssistantService.explainScan(
        stage: (_analysisResults['stage'] ?? 'Unknown').toString(),
        confidence: (_analysisResults['confidence'] as num?)?.toDouble() ?? 0,
        feedingAdvice: _buildFeedingAdvice(),
        nextStep: _buildNextStep(),
      );

      if (!mounted) {
        return;
      }

      final generatedText = result.text.trim();
      final modelSummary = _buildModelBasedExplanation();
      setState(() {
        _aiExplanationText = generatedText.isEmpty
            ? modelSummary
            : '$generatedText\n\n$modelSummary';
        _aiExplanationWasCached = result.cached;
        _aiExplanationError = null;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _aiExplanationText = _buildModelBasedExplanation(aiUnavailable: true);
        _aiExplanationError = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isAiExplanationLoading = false;
        });
      }
    }
  }

  void _retakeScan() {
    Navigator.pop(context);
  }

  void _navigateHome() {
    if (!mounted) {
      return;
    }
    Navigator.of(context, rootNavigator: true)
        .pushNamedAndRemoveUntil('/home', (route) => false);
  }

  Future<void> _saveSamplingResults(String uid) async {
    final pondId = widget.samplingPondId;
    final pondName = widget.samplingPondName;
    final sessionId = widget.samplingSessionId;
    if (pondId == null || sessionId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sampling session is missing. Please try again.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    String? imageUrl;
    try {
      try {
        final imageFile = File(widget.imagePath);
        final appDir = await getApplicationDocumentsDirectory();
        final scanDir = Directory('${appDir.path}/scans/$uid');
        if (!await scanDir.exists()) await scanDir.create(recursive: true);
        final localPath =
            '${scanDir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await imageFile.copy(localPath);
        imageUrl = localPath;
      } catch (e) {
        debugPrint('Failed to save image locally: $e');
      }

      final scanRecord = ScanRecord.fromAnalysisMap(
        _analysisResults,
        scanType: 'sampling',
        imageUrl: imageUrl,
        pondName: pondName,
        samplingSessionId: sessionId,
      );

      await _scanRepository.saveScanOnly(
        uid: uid,
        pondId: pondId,
        scanRecord: scanRecord,
      );

      final count = await _incrementSamplingSession(
        uid: uid,
        pondId: pondId,
        sessionId: sessionId,
        targetCount: widget.samplingTargetCount,
      );

      if (count < widget.samplingTargetCount) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Sampling saved ($count/${widget.samplingTargetCount}). Continue scanning.',
              ),
              backgroundColor: const Color(0xFF0066CC),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
          Navigator.pop(context);
        }
        return;
      }

      final majorityRecord = await _computeSamplingMajority(
        uid: uid,
        pondId: pondId,
        sessionId: sessionId,
      );

      if (majorityRecord == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Unable to compute sampling majority.'),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      final summaryRecord = _copyScanRecordWithOverrides(
        majorityRecord,
        scanType: 'sampling_summary',
        framesAnalyzed: widget.samplingTargetCount,
        imageUrl: null,
        pondName: pondName,
      );

      await _scanRepository.saveScanAndLatestWithSummary(
        uid: uid,
        pondId: pondId,
        scanRecord: summaryRecord,
        latestSummary: summaryRecord.toLatestScanSummary(),
      );

      await _finalizeSamplingSession(
        uid: uid,
        pondId: pondId,
        sessionId: sessionId,
        majorityStage: summaryRecord.stage,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sampling complete. Stage updated.'),
            backgroundColor: Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
          ),
        );
        _navigateHome();
      }
    } catch (e) {
      debugPrint('Error saving sampling results: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save sampling scan: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  DocumentReference<Map<String, dynamic>> _samplingSessionRef(
    String uid,
    String pondId,
    String sessionId,
  ) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .doc(pondId)
        .collection('sampling_sessions')
        .doc(sessionId);
  }

  Future<int> _incrementSamplingSession({
    required String uid,
    required String pondId,
    required String sessionId,
    required int targetCount,
  }) async {
    final ref = _samplingSessionRef(uid, pondId, sessionId);
    return FirebaseFirestore.instance.runTransaction((txn) async {
      final snapshot = await txn.get(ref);
      final current = snapshot.data();
      final count = (current?['count'] as int? ?? 0) + 1;
      final updates = {
        'count': count,
        'lastSampleAt': FieldValue.serverTimestamp(),
        'status': count >= targetCount ? 'complete' : 'active',
        if (count >= targetCount) 'completedAt': FieldValue.serverTimestamp(),
      };
      txn.set(ref, updates, SetOptions(merge: true));
      return count;
    });
  }

  Future<void> _finalizeSamplingSession({
    required String uid,
    required String pondId,
    required String sessionId,
    required String majorityStage,
  }) async {
    final ref = _samplingSessionRef(uid, pondId, sessionId);
    await ref.set(
      {
        'status': 'complete',
        'completedAt': FieldValue.serverTimestamp(),
        'majorityStage': majorityStage,
      },
      SetOptions(merge: true),
    );
  }

  Future<ScanRecord?> _computeSamplingMajority({
    required String uid,
    required String pondId,
    required String sessionId,
  }) async {
    final scansSnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .doc(pondId)
        .collection('scans')
        .where('samplingSessionId', isEqualTo: sessionId)
        .get();

    if (scansSnapshot.docs.isEmpty) {
      return null;
    }

    final Map<String, List<ScanRecord>> byStage = {};
    for (final doc in scansSnapshot.docs) {
      final record = ScanRecord.fromMap(doc.data());
      final stageKey = record.stage.trim();
      if (stageKey.isEmpty) {
        continue;
      }
      byStage.putIfAbsent(stageKey, () => []).add(record);
    }

    if (byStage.isEmpty) {
      return null;
    }

    String? majorityStage;
    int maxCount = 0;
    double maxAvgConfidence = -1;
    for (final entry in byStage.entries) {
      final count = entry.value.length;
      final avgConfidence = entry.value
              .map((r) => r.confidence)
              .fold<double>(0, (sum, v) => sum + v) /
          count;
      if (count > maxCount ||
          (count == maxCount && avgConfidence > maxAvgConfidence)) {
        maxCount = count;
        maxAvgConfidence = avgConfidence;
        majorityStage = entry.key;
      }
    }

    final candidates = byStage[majorityStage] ?? [];
    if (candidates.isEmpty) {
      return null;
    }

    candidates.sort((a, b) => b.confidence.compareTo(a.confidence));
    return candidates.first;
  }

  ScanRecord _copyScanRecordWithOverrides(
    ScanRecord source, {
    String? scanType,
    int? framesAnalyzed,
    String? imageUrl,
    String? pondName,
  }) {
    return ScanRecord(
      size: source.size,
      representativeSizeCm: source.representativeSizeCm,
      sizeRangeCm: source.sizeRangeCm,
      weightRangeG: source.weightRangeG,
      sizeMode: source.sizeMode,
      confidence: source.confidence,
      stage: source.stage,
      stageNumber: source.stageNumber,
      feedType: source.feedType,
      feedAmount: source.feedAmount,
      feedFrequency: source.feedFrequency,
      nextStage: source.nextStage,
      daysToNextStage: source.daysToNextStage,
      imageUrl: imageUrl ?? source.imageUrl,
      pondName: pondName ?? source.pondName,
      scanType: scanType ?? source.scanType,
      framesAnalyzed: framesAnalyzed ?? source.framesAnalyzed,
      scannedAt: source.scannedAt,
    );
  }

  Future<void> _saveResults() async {
    if (_analysisResults.isEmpty) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    if (widget.isSampling) {
      await _saveSamplingResults(uid);
      return;
    }

    late QuerySnapshot<Map<String, dynamic>> pondsSnapshot;
    try {
      final pondsQuery = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .orderBy('name');

      // Prefer cached ponds to avoid long offline delays.
      pondsSnapshot = await pondsQuery.get(
        const GetOptions(source: Source.cache),
      );
      if (pondsSnapshot.docs.isEmpty) {
        pondsSnapshot = await pondsQuery
            .get()
            .timeout(const Duration(seconds: 4));
      }
    } catch (e) {
      if (mounted) {
        final message = friendlyFirestoreMessage(
          e,
          fallback: 'Unable to load ponds. Please try again.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: _saveResults,
            ),
          ),
        );
      }
      return;
    }

    if (pondsSnapshot.docs.isEmpty) {
      if (mounted) {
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
      }
      return;
    }

    // Show pond picker dialog
    final selectedPond = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Select Pond'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: pondsSnapshot.docs.length,
              itemBuilder: (context, index) {
                final doc = pondsSnapshot.docs[index];
                final data = doc.data();
                return ListTile(
                  leading: const Icon(Icons.water, color: Color(0xFF0066CC)),
                  title: Text(data['name'] ?? 'Unnamed Pond'),
                  subtitle: Text('${data['fishCount'] ?? 0} fish'),
                  onTap: () => Navigator.pop(ctx, {'id': doc.id, ...data}),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (selectedPond == null) return;

    String? imageUrl;
    try {
      // Save image locally
      try {
        final imageFile = File(widget.imagePath);
        final appDir = await getApplicationDocumentsDirectory();
        final scanDir = Directory('${appDir.path}/scans/$uid');
        if (!await scanDir.exists()) await scanDir.create(recursive: true);
        final localPath =
            '${scanDir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await imageFile.copy(localPath);
        imageUrl = localPath;
      } catch (e) {
        debugPrint('Failed to save image locally: $e');
      }

      final scanRecord = ScanRecord.fromAnalysisMap(
        _analysisResults,
        scanType: 'image',
        imageUrl: imageUrl,
        pondName: selectedPond['name'] as String?,
      );

      await _scanRepository.saveScanAndLatest(
        uid: uid,
        pondId: selectedPond['id'] as String,
        scanRecord: scanRecord,
      );

      // Best effort: flush any previously queued scan saves now that we are online.
      await PendingScanQueue.processPending(uid);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved to ${selectedPond['name']}!'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        _navigateHome();
      }
    } catch (e) {
      debugPrint('Error saving results: $e');
      if (isLikelyNetworkError(e)) {
        try {
          final queuedRecord = ScanRecord.fromAnalysisMap(
            _analysisResults,
            scanType: 'image',
            imageUrl: imageUrl,
            pondName: selectedPond['name'] as String?,
          );
          final queueLatestPayload = queuedRecord.toLatestScanSummary();

          await PendingScanQueue.enqueue(
            uid,
            PendingScanJob(
              jobId:
                  '${selectedPond['id']}-${DateTime.now().millisecondsSinceEpoch}-image',
              pondId: selectedPond['id'] as String,
              pondName: (selectedPond['name'] as String?) ?? 'Unknown Pond',
              scanType: 'image',
              queuedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
              scanData: queuedRecord,
              latestScanData: queueLatestPayload,
            ),
          );

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'No internet. Scan was queued and will sync automatically when online.',
                ),
                backgroundColor: Colors.orange,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );

            setState(() {
              _savedOffline = true;
            });
          }
          return;
        } catch (queueError) {
          debugPrint('Failed to queue pending scan: $queueError');
        }
      }

      if (mounted) {
        final message = friendlyFirestoreMessage(
          e,
          fallback: 'Failed to save results. Please try again.',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            action: SnackBarAction(
              label: 'Retry',
              textColor: Colors.white,
              onPressed: _saveResults,
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Header with close button
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                  if (_showResults)
                    IconButton(
                      onPressed: _savedOffline ? _navigateHome : _saveResults,
                      icon: Icon(
                        _savedOffline ? Icons.arrow_back : Icons.check,
                        color: _savedOffline
                            ? Colors.white
                            : const Color(0xFF4CAF50),
                        size: 28,
                      ),
                    ),
                ],
              ),
            ),

            // Image Preview
            Expanded(
              flex: 2,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.file(
                    File(_previewImagePath ?? widget.imagePath),
                    fit: BoxFit.cover,
                    cacheWidth: _previewCacheWidth(context),
                    cacheHeight: _previewCacheHeight(context),
                    filterQuality: FilterQuality.low,
                  ),
                ),
              ),
            ),

            // Analysis/Results Section
            Expanded(
              flex: 3,
              child: Container(
                margin: const EdgeInsets.only(top: 20),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(30),
                    topRight: Radius.circular(30),
                  ),
                ),
                child: _hasError
                    ? _buildErrorView()
                    : _isLowConfidence
                    ? _buildLowConfidenceView()
                    : _isAnalyzing
                    ? _buildAnalyzingView()
                    : _showResults
                    ? _buildResultsView()
                    : const SizedBox(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLowConfidenceView() {
    final ambientLuma = (_analysisResults['ambientLuma'] as num?)?.toDouble();
    final uncertaintyReason = (_analysisResults['uncertaintyReason'] ?? '')
        .toString();
    final possibleNonTilapia = _isUnknownNonTilapia;

    final guidanceText = possibleNonTilapia
        ? 'Very low confidence was detected, so this image is treated as unknown/non-tilapia.\nPlease re-capture a clear image of one tilapia before scanning again.'
        : 'Uncertain Classification is shown only when confidence is very low (< 70%).\nPlease re-capture with one centered tilapia and good lighting.';

    final tipText = possibleNonTilapia
        ? 'Tip: Use a single tilapia in frame, avoid other objects, and keep the fish centered with good lighting.'
        : 'Tip: Move closer, keep one fish in frame, and avoid blur or reflections.';

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(30),
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.blur_on,
                    color: Colors.orange,
                    size: 60,
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  possibleNonTilapia
                      ? 'Unknown / Non-Tilapia Detected'
                      : 'Uncertain Classification',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Text(
                    guidanceText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: Colors.grey[600],
                      height: 1.5,
                    ),
                  ),
                ),
                if (!possibleNonTilapia &&
                    (uncertaintyReason ==
                            'very_low_light_and_weak_class_separation' ||
                        (ambientLuma != null && ambientLuma < 78))) ...[
                  const SizedBox(height: 14),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFE0B2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.dark_mode, size: 16, color: Colors.orange),
                        SizedBox(width: 8),
                        Text(
                          'Low lighting detected',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFE65100),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3E0),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.orange.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lightbulb_outline,
                          color: Colors.orange,
                          size: 24,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tipText,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.orange[800],
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _retakeScan,
                      icon: const Icon(Icons.camera_alt),
                      label: const Text('Re-capture Tilapia'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAnalyzingView() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0066CC), Color(0xFF00B4D8)],
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0066CC).withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: const SizedBox(
            width: 60,
            height: 60,
            child: CircularProgressIndicator(
              color: Colors.white,
              strokeWidth: 4,
            ),
          ),
        ),
        const SizedBox(height: 30),
        const Text(
          'Analyzing Fish...',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A1A),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'AI is classifying growth stage and deriving\nreference size/weight ranges',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: Colors.grey, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildErrorView() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            color: Colors.red.withOpacity(0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.error_outline, color: Colors.red, size: 60),
        ),
        const SizedBox(height: 30),
        const Text(
          'Analysis Failed',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A1A),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            _errorMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              color: Colors.grey,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 30),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _analyzeImage,
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0066CC),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResultsView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Success Header
          Center(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle,
                    color: Color(0xFF4CAF50),
                    size: 48,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Analysis Complete!',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_analysisResults['confidence']}% Confidence',
                  style: TextStyle(fontSize: 15, color: Colors.grey[600]),
                ),
              ],
            ),
          ),

          const SizedBox(height: 30),

          // Size and Stage Cards
          Row(
            children: [
              Expanded(
                child: _buildInfoCard(
                  icon: Icons.straighten,
                  label: 'Est. Size Range',
                  value:
                      (_analysisResults['sizeRangeCm'] ??
                              '${_analysisResults['size']} cm')
                          .toString(),
                  color: const Color(0xFF0066CC),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildInfoCard(
                  icon: Icons.layers,
                  label: 'Predicted Feed Stage',
                  value: _analysisResults['stage'],
                  color: const Color(0xFF00B4D8),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          _buildRecommendationCard(
            icon: Icons.monitor_weight,
            title: 'Approx Weight',
            value: (_analysisResults['weightRangeG'] ?? 'N/A').toString(),
            color: const Color(0xFF6D4C41),
          ),

          const SizedBox(height: 8),

          Text(
            'Reference only: size and weight are derived from predicted stage, not direct physical measurement.',
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey[600],
              height: 1.4,
            ),
          ),

          const SizedBox(height: 16),

          // Recommended feed plan
          const Text(
            'Recommended Feed Plan',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1A1A),
            ),
          ),
          const SizedBox(height: 16),

          _buildRecommendationCard(
            icon: Icons.fastfood,
            title: 'Feed Type',
            value: _analysisResults['feedType'],
            color: const Color(0xFFFF6B35),
          ),

          const SizedBox(height: 12),

          _buildRecommendationCard(
            icon: Icons.schedule,
            title: 'Frequency',
            value: _analysisResults['feedFrequency'],
            color: const Color(0xFF4CAF50),
          ),

          const SizedBox(height: 24),

          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FBFF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF0066CC).withOpacity(0.18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome,
                      color: Color(0xFF0066CC),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'AI Scan Explanation',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                    const Spacer(),
                    if (_aiExplanationWasCached)
                      Text(
                        'cached',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey[600],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _isAiExplanationLoading
                      ? 'Generating practical explanation...'
                      : _aiExplanationText ??
                            _aiExplanationError ??
                            'AI explanation will appear here.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: _aiExplanationError == null
                        ? const Color(0xFF334455)
                        : Colors.red[700],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Additional Tips
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F7FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF0066CC).withOpacity(0.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.lightbulb_outline,
                      color: const Color(0xFF0066CC),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Tips & Insights',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1A1A1A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...(_analysisResults['recommendations'] as List).map<Widget>((
                  tip,
                ) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0066CC),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tip,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[700],
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Action Buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _retakeScan,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retake'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0066CC),
                    side: const BorderSide(color: Color(0xFF0066CC), width: 2),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _savedOffline ? _navigateHome : _saveResults,
                  icon: Icon(_savedOffline ? Icons.arrow_back : Icons.save),
                  label: Text(_savedOffline ? 'Back' : 'Save'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0066CC),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.3), width: 2),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1A1A),
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 13, color: Colors.grey[600])),
        ],
      ),
    );
  }

  Widget _buildRecommendationCard({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
