import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:tilapia_manager/services/ai_assistant_service.dart';
import 'package:tilapia_manager/services/tilapia_detector.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/pending_scan_queue.dart';
import 'package:tilapia_manager/services/performance_diagnostics.dart';
import 'package:tilapia_manager/services/scan_repository.dart';

class VideoPreviewScreen extends StatefulWidget {
  final String videoPath;

  const VideoPreviewScreen({
    super.key,
    required this.videoPath,
  });

  @override
  State<VideoPreviewScreen> createState() => _VideoPreviewScreenState();
}

class _VideoPreviewScreenState extends State<VideoPreviewScreen> {
  late VideoPlayerController _videoController;
  bool _isVideoInitialized = false;

  bool _isExtracting = false;
  bool _isAnalyzing = false;
  bool _showResults = false;
  bool _hasError = false;
  bool _isAiExplanationLoading = false;
  bool _aiExplanationWasCached = false;
  String _errorMessage = '';
  String? _aiExplanationText;
  String? _aiExplanationError;
  String _statusMessage = '';
  double _progress = 0.0;

  Map<String, dynamic> _analysisResults = {};
  final TilapiaDetector _detector = TilapiaDetector();
  final ScanRepository _scanRepository = ScanRepository();
  final AiAssistantService _aiAssistantService = AiAssistantService();

  // Extracted frame paths
  List<String> _framePaths = [];

  @override
  void initState() {
    super.initState();
    _initializeVideo();
  }

  @override
  void dispose() {
    _videoController.dispose();
    _detector.dispose();
    // Clean up extracted frames
    for (final path in _framePaths) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _initializeVideo() async {
    _videoController = VideoPlayerController.file(File(widget.videoPath));
    try {
      await _videoController.initialize();
      setState(() {
        _isVideoInitialized = true;
      });
      _videoController.setLooping(true);
      _videoController.play();

      // Auto-start analysis
      _extractAndAnalyze();
    } catch (e) {
      debugPrint('Error initializing video: $e');
      setState(() {
        _hasError = true;
        _errorMessage = 'Failed to load video. Please try again.';
      });
    }
  }

  /// Extract frames from the video at regular intervals using video_thumbnail.
  /// This uses native platform APIs to decode MP4/video frames reliably.
  Future<List<String>> _extractFrames() async {
    final List<String> framePaths = [];
    final duration = _videoController.value.duration;

    if (duration.inMilliseconds == 0) {
      throw Exception('Video has no duration');
    }

    // Pause video during extraction
    await _videoController.pause();

    // Adaptive extraction budget: fewer frames keeps UI responsive on low-end devices.
    final int durationSeconds = duration.inSeconds;
    final int maxFrames = durationSeconds <= 3
      ? 4
      : durationSeconds <= 5
        ? 6
        : 8;
    final int totalMs = duration.inMilliseconds;
    // Avoid first/last 5% to skip blank start/end frames
    final int startMs = (totalMs * 0.05).round();
    final int endMs = (totalMs * 0.95).round();
    final int spanMs = endMs - startMs;
    final int intervalMs = spanMs ~/ maxFrames;

    final tempDir = Directory.systemTemp;
    final frameDir = Directory(
        '${tempDir.path}/tilapia_frames_${DateTime.now().millisecondsSinceEpoch}');
    await frameDir.create(recursive: true);

    for (int i = 0; i < maxFrames; i++) {
      final positionMs = startMs + (i * intervalMs);

      setState(() {
        _statusMessage = 'Extracting frame ${i + 1} / $maxFrames...';
        _progress = (i + 1) / maxFrames * 0.3; // 0-30% for extraction
      });

      try {
        // Use video_thumbnail to extract a JPEG frame at the given timestamp
        final thumbnailPath = await VideoThumbnail.thumbnailFile(
          video: widget.videoPath,
          thumbnailPath: frameDir.path,
          imageFormat: ImageFormat.JPEG,
          maxHeight: 480,
          quality: 75,
          timeMs: positionMs,
        );

        if (thumbnailPath != null && await File(thumbnailPath).exists()) {
          framePaths.add(thumbnailPath);
        }
      } catch (e) {
        debugPrint('Error extracting frame $i at ${positionMs}ms: $e');
      }
    }

    return framePaths;
  }

  Future<void> _extractAndAnalyze() async {
    final totalStopwatch = Stopwatch()..start();
    final extractionStopwatch = Stopwatch();
    final inferenceStopwatch = Stopwatch();

    setState(() {
      _isExtracting = true;
      _isAnalyzing = false;
      _hasError = false;
      _isAiExplanationLoading = false;
      _aiExplanationText = null;
      _aiExplanationError = null;
      _aiExplanationWasCached = false;
      _statusMessage = 'Preparing video analysis...';
      _progress = 0.0;
    });

    try {
      // Step 1: Extract frames
      extractionStopwatch.start();
      _framePaths = await _extractFrames();
      extractionStopwatch.stop();

      if (_framePaths.isEmpty) {
        throw Exception(
          'Could not extract frames from this video.\n'
          'Try using "Take Photo" for best results, or ensure\n'
          'the video has good lighting and a clear view of the fish.',
        );
      }

      setState(() {
        _isExtracting = false;
        _isAnalyzing = true;
        _statusMessage = 'Loading AI model...';
        _progress = 0.35;
      });

      // Step 2: Load model
      inferenceStopwatch.start();
      await _detector.loadModel();

      setState(() {
        _statusMessage = 'Analyzing ${_framePaths.length} frames...';
        _progress = 0.5;
      });

      // Step 3: Run multi-frame analysis
      final results = await _detector.detectFishFromFrames(_framePaths);
      inferenceStopwatch.stop();
      totalStopwatch.stop();

      PerformanceDiagnostics.record(
        source: 'video',
        framesExtracted: _framePaths.length,
        extractionMs: extractionStopwatch.elapsedMilliseconds,
        inferenceMs: inferenceStopwatch.elapsedMilliseconds,
        totalMs: totalStopwatch.elapsedMilliseconds,
      );

      setState(() {
        _analysisResults = results;
        _isAnalyzing = false;
        _showResults = true;
        _progress = 1.0;
      });

      unawaited(_generateAiExplanation());
    } catch (e) {
      debugPrint('Error in video analysis: $e');
      setState(() {
        _isExtracting = false;
        _isAnalyzing = false;
        _hasError = true;
        _errorMessage = e.toString();
      });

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

  void _retakeScan() {
    Navigator.pop(context);
  }

  String _buildFeedingAdvice() {
    final feedType = (_analysisResults['feedType'] ?? '').toString().trim();
    final frequency = (_analysisResults['feedFrequency'] ?? '').toString().trim();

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
    final confidence = (_analysisResults['confidence'] as num?)?.toDouble() ?? 0;
    final feedType = (_analysisResults['feedType'] ?? '').toString().trim();
    final frequency = (_analysisResults['feedFrequency'] ?? '').toString().trim();
    final sizeRange = (_analysisResults['sizeRangeCm'] ?? '').toString().trim();
    final weightRange = (_analysisResults['weightRangeG'] ?? '').toString().trim();
    final nextStage = (_analysisResults['nextStage'] ?? '').toString().trim();
    final daysToNext = (_analysisResults['daysToNextStage'] as num?)?.toInt();
    final recs = (_analysisResults['recommendations'] as List?)
            ?.whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];

    final lines = <String>[];
    if (aiUnavailable) {
      lines.add('AI service is currently unavailable. Showing model-based guidance.');
      lines.add('');
    }

    lines.add('Here are key points from your scan result:');
    lines.add('- Predicted stage: $stage (${confidence.toStringAsFixed(1)}% confidence).');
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
      lines.add('- Transition target: move to $nextStage in about $daysToNext days if growth stays consistent.');
    }
    if (confidence < 70) {
      lines.add('- Confidence is moderate; run another scan with better lighting and a clearer fish view to confirm.');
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

  Future<void> _saveResults() async {
    if (_analysisResults.isEmpty) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    late QuerySnapshot<Map<String, dynamic>> pondsSnapshot;
    try {
      // Fetch user's ponds
      pondsSnapshot = await runWithRetry(
        () => FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .orderBy('name')
            .get(),
      );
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
      // Save best frame locally
      try {
        final bestFramePath = _analysisResults['bestFramePath'] as String?;
        if (bestFramePath != null) {
          final imageFile = File(bestFramePath);
          final appDir = await getApplicationDocumentsDirectory();
          final scanDir = Directory('${appDir.path}/scans/$uid');
          if (!await scanDir.exists()) await scanDir.create(recursive: true);
          final localPath = '${scanDir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg';
          await imageFile.copy(localPath);
          imageUrl = localPath;
        }
      } catch (e) {
        debugPrint('Failed to save image locally: $e');
      }

      final scanRecord = ScanRecord.fromAnalysisMap(
        _analysisResults,
        scanType: 'video',
        imageUrl: imageUrl,
        pondName: selectedPond['name'] as String?,
        framesAnalyzed: (_analysisResults['framesAnalyzed'] as num?)?.toInt(),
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
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      }
    } catch (e) {
      debugPrint('Error saving results: $e');
      if (isLikelyNetworkError(e)) {
        try {
          final queuedRecord = ScanRecord.fromAnalysisMap(
            _analysisResults,
            scanType: 'video',
            imageUrl: imageUrl,
            pondName: selectedPond['name'] as String?,
            framesAnalyzed: (_analysisResults['framesAnalyzed'] as num?)?.toInt(),
          );
          final queueLatestPayload = queuedRecord.toLatestScanSummary();

          await PendingScanQueue.enqueue(
            uid,
            PendingScanJob(
              jobId: '${selectedPond['id']}-${DateTime.now().millisecondsSinceEpoch}-video',
              pondId: selectedPond['id'] as String,
              pondName: (selectedPond['name'] as String?) ?? 'Unknown Pond',
              scanType: 'video',
              queuedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
              scanData: queuedRecord,
              latestScanData: queueLatestPayload,
            ),
          );

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'No internet. Video scan was queued and will sync automatically when online.',
                ),
                backgroundColor: Colors.orange,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );
            Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
          }
          return;
        } catch (queueError) {
          debugPrint('Failed to queue pending video scan: $queueError');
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
            // Header
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white, size: 28),
                  ),
                  Row(
                    children: [
                      const Icon(Icons.videocam, color: Color(0xFFFF6B35), size: 20),
                      const SizedBox(width: 6),
                      const Text(
                        'Video Analysis',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (_showResults)
                    IconButton(
                      onPressed: _saveResults,
                      icon: const Icon(Icons.check, color: Color(0xFF4CAF50), size: 28),
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),

            // Video Preview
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
                  child: _isVideoInitialized
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            AspectRatio(
                              aspectRatio: _videoController.value.aspectRatio,
                              child: VideoPlayer(_videoController),
                            ),
                            // Play/Pause overlay
                            Positioned.fill(
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _videoController.value.isPlaying
                                        ? _videoController.pause()
                                        : _videoController.play();
                                  });
                                },
                                child: AnimatedOpacity(
                                  opacity: _videoController.value.isPlaying ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Container(
                                    color: Colors.black26,
                                    child: const Center(
                                      child: Icon(
                                        Icons.play_circle_fill,
                                        color: Colors.white70,
                                        size: 64,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                ),
              ),
            ),

            // Results Section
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
                    : (_isExtracting || _isAnalyzing)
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
              colors: [Color(0xFFFF6B35), Color(0xFFFF8F6B)],
            ),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFF6B35).withOpacity(0.3),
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
        Text(
          _isExtracting ? 'Extracting Frames...' : 'Analyzing Fish...',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A1A),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _statusMessage,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 15,
            color: Colors.grey,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 60),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: _progress,
              backgroundColor: Colors.grey[200],
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFF6B35)),
              minHeight: 8,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${(_progress * 100).toInt()}%',
          style: TextStyle(
            fontSize: 13,
            color: Colors.grey[600],
            fontWeight: FontWeight.w600,
          ),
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
            style: const TextStyle(fontSize: 15, color: Colors.grey, height: 1.5),
          ),
        ),
        const SizedBox(height: 30),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _retakeScan,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Go Back'),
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
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _extractAndAnalyze,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF6B35),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResultsView() {
    final framesAnalyzed = _analysisResults['framesAnalyzed'] ?? 1;
    final totalFrames = _analysisResults['totalFrames'] ?? 1;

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
                  decoration: const BoxDecoration(
                    color: Color(0xFFE8F5E9),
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
                  'Video Analysis Complete!',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_analysisResults['confidence']}% Confidence · $framesAnalyzed frames analyzed',
                  style: TextStyle(fontSize: 14, color: Colors.grey[600]),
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
                  value: (_analysisResults['sizeRangeCm'] ?? '${_analysisResults['size']} cm').toString(),
                  color: const Color(0xFF0066CC),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildInfoCard(
                  icon: Icons.layers,
                  label: 'Predicted Growth Stage',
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

          // Vote Summary Card
          if (_analysisResults['voteSummary'] != null) ...[
            const Text(
              'Frame-by-Frame Votes',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1A1A1A),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F7FA),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey[200]!),
              ),
              child: Column(
                children: (_analysisResults['voteSummary'] as Map<String, dynamic>)
                    .entries
                    .map((entry) {
                  final data = entry.value as Map<String, dynamic>;
                  final votes = data['votes'] as int;
                  final avgConf = data['avgConfidence'] as double;
                  final fraction = totalFrames > 0 ? votes / totalFrames : 0.0;
                  final isWinner = entry.key == _analysisResults['detectedClass'];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 70,
                          child: Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: isWinner ? FontWeight.bold : FontWeight.w500,
                              color: isWinner ? const Color(0xFF0066CC) : Colors.grey[700],
                            ),
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: fraction,
                              backgroundColor: Colors.grey[200],
                              valueColor: AlwaysStoppedAnimation<Color>(
                                isWinner ? const Color(0xFF0066CC) : Colors.grey[400]!,
                              ),
                              minHeight: 10,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 80,
                          child: Text(
                            '$votes votes (${avgConf.toStringAsFixed(0)}%)',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[600],
                              fontWeight: isWinner ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 24),
          ],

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

          // Tips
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
                const Row(
                  children: [
                    Icon(Icons.lightbulb_outline, color: Color(0xFF0066CC), size: 20),
                    SizedBox(width: 8),
                    Text(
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
                ...(_analysisResults['recommendations'] as List).map<Widget>((tip) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF0066CC),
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
                }),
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
                  onPressed: _saveResults,
                  icon: const Icon(Icons.save),
                  label: const Text('Save'),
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
