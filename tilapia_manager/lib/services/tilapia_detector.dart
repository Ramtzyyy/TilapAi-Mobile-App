import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

/// Service class for TensorFlow Lite tilapia stage classification with
/// stage-based size and weight reference ranges.
class TilapiaDetector {
  // Shared interpreter cache reused across detector instances/screens.
  static Interpreter? _sharedInterpreter;
  static Future<Interpreter>? _sharedLoadFuture;
  static Map<String, dynamic>? _sharedModelMetadata;
  static Future<Map<String, dynamic>?>? _sharedMetadataLoadFuture;

  Interpreter? _interpreter;
  bool _isModelLoaded = false;

  // Model input/output shapes
  static const int inputSize = 224;
  static const int numChannels = 3; // RGB
  static const int numClasses = 5;  // Fry, Booster, Starter, Grower, Finisher
  static const double confidenceThreshold = 60.0; // below this = low quality

  // Class labels matching model output order
  static const List<String> classLabels = [
    'Booster',   // index 0 (alphabetical)
    'Finisher',  // index 1
    'Fry',       // index 2
    'Grower',    // index 3
    'Starter',   // index 4
];

static const List<double> classSizes = [
    3.0,   // Booster
    25.0,  // Finisher
    1.0,   // Fry
    15.0,  // Grower
    7.0,   // Starter
];

  Future<Map<String, dynamic>?> _loadModelMetadata() async {
    if (_sharedModelMetadata != null) {
      return _sharedModelMetadata;
    }

    try {
      _sharedMetadataLoadFuture ??= () async {
        final raw = await rootBundle.loadString('assets/model/tilapia_metadata.json');
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
        return null;
      }();

      _sharedModelMetadata = await _sharedMetadataLoadFuture;
      _sharedMetadataLoadFuture = null;
      return _sharedModelMetadata;
    } catch (e) {
      _sharedMetadataLoadFuture = null;
      print('Model metadata not loaded: $e');
      return null;
    }
  }

  /// Load the TFLite model
  Future<void> loadModel() async {
    if (_isModelLoaded && _interpreter != null) {
      return;
    }

    try {
      if (_sharedInterpreter != null) {
        _interpreter = _sharedInterpreter;
        _isModelLoaded = true;
        print('TFLite model reused from cache');
        return;
      }

      _sharedLoadFuture ??= Interpreter.fromAsset('assets/model/tilapia.tflite');
      _sharedInterpreter = await _sharedLoadFuture;
      _sharedLoadFuture = null;

      _interpreter = _sharedInterpreter;
      _isModelLoaded = true;
      print('TFLite model loaded successfully');
      print('Model input shape: ${_interpreter?.getInputTensors()}');
      print('Model output shape: ${_interpreter?.getOutputTensors()}');

      final metadata = await _loadModelMetadata();
      if (metadata != null) {
        final version = metadata['model_version'];
        final date = metadata['training_date_utc'];
        final runtimeContract = metadata['runtime_contract'];
        print('Model metadata loaded. version=$version date=$date');
        if (runtimeContract is Map) {
          final threshold = runtimeContract['confidence_threshold_percent'];
          print('Metadata threshold: $threshold');
        }
      }
    } catch (e) {
      _sharedLoadFuture = null;
      print('Error loading TFLite model: $e');
      _isModelLoaded = false;
      rethrow;
    }
  }

  /// Check if model is loaded
  bool get isModelLoaded => _isModelLoaded;

  /// Preprocess image for model input (EfficientNet preprocessing)
  List<List<List<List<double>>>> _preprocessImage(img.Image image) {
    // Center-crop to square before resizing to avoid aspect-ratio distortion.
    // Without this, portrait and landscape images get stretched differently,
    // causing orientation-dependent classification results.
    final int cropSize = image.width < image.height ? image.width : image.height;
    final int offsetX = (image.width - cropSize) ~/ 2;
    final int offsetY = (image.height - cropSize) ~/ 2;
    img.Image croppedImage = img.copyCrop(
      image,
      x: offsetX,
      y: offsetY,
      width: cropSize,
      height: cropSize,
    );

    img.Image resizedImage = img.copyResize(
      croppedImage,
      width: inputSize,
      height: inputSize,
      interpolation: img.Interpolation.linear,
    );

    // Pass raw [0, 255] pixel values — the EfficientNet preprocess_input
    // is already baked into the TFLite model from training, so no
    // additional normalization is needed here.
    List<List<List<List<double>>>> input = List.generate(
      1,
      (index) => List.generate(
        inputSize,
        (y) => List.generate(
          inputSize,
          (x) {
            final pixel = resizedImage.getPixel(x, y);
            double r = pixel.r.toDouble();
            double g = pixel.g.toDouble();
            double b = pixel.b.toDouble();
            return [r, g, b];
          },
        ),
      ),
    );

    return input;
  }

  /// Run inference on the image
  Future<Map<String, dynamic>> detectFish(String imagePath) async {
    if (!_isModelLoaded || _interpreter == null) {
      throw Exception('Model not loaded. Call loadModel() first.');
    }

    try {
      // Load and decode the image
      File imageFile = File(imagePath);
      Uint8List imageBytes = await imageFile.readAsBytes();
      img.Image? image = img.decodeImage(imageBytes);

      if (image == null) {
        throw Exception('Failed to decode image');
      }

      // Fix EXIF orientation (camera photos are often stored rotated)
      image = img.bakeOrientation(image);

      // Orientation robustness: classify across rotations and keep the
      // highest-confidence result so portrait/landscape shots are consistent.
      final classification = _classifyImageWithRotationSearch(
        image,
        const [0, 90, 180, 270],
      );

      final int detectedClass = classification['classIndex'] as int;
      final double maxScore = classification['confidence'] as double;
      final List<double> scores =
          List<double>.from(classification['scores'] as List<double>);

      double confidence = maxScore * 100;
      double predictedSize = classSizes[detectedClass];
      String detectedLabel = classLabels[detectedClass];

      print('Detected class: $detectedLabel (index: $detectedClass)');
      print('Confidence: ${confidence.toStringAsFixed(1)}%');
      print('All scores: $scores');

      // Low confidence means uncertain classification for this stage model.
      if (confidence < confidenceThreshold) {
        return {
          'isLowConfidence': true,
          'confidence': double.parse(confidence.toStringAsFixed(1)),
          'allScores': scores,
          'classifierScope': 'tilapia_stage_5_class',
          'uncertaintyPolicy':
              'accept_stage_if_confidence_gte_${confidenceThreshold.toStringAsFixed(0)}',
          'uncertaintyReason':
              'low_confidence_no_explicit_non_tilapia_class',
        };
      }

      // Get feed stage info based on predicted size
      Map<String, dynamic> feedInfo = _getFeedStageInfo(predictedSize);

      return {
        'size': predictedSize,
        'representativeSizeCm': feedInfo['representativeSizeCm'],
        'sizeRangeCm': feedInfo['sizeRangeCm'],
        'weightRangeG': feedInfo['weightRangeG'],
        'sizeMode': feedInfo['sizeMode'],
        'confidence': double.parse(confidence.toStringAsFixed(1)),
        'classifierScope': 'tilapia_stage_5_class',
        'uncertaintyPolicy':
            'accept_stage_if_confidence_gte_${confidenceThreshold.toStringAsFixed(0)}',
        'detectedClass': detectedLabel,
        'allScores': scores,
        'stage': feedInfo['stage'],
        'stageNumber': feedInfo['stageNumber'],
        'feedType': feedInfo['feedType'],
        'feedAmount': feedInfo['feedAmount'],
        'feedFrequency': feedInfo['feedFrequency'],
        'nextStage': feedInfo['nextStage'],
        'daysToNextStage': feedInfo['daysToNextStage'],
        'recommendations': feedInfo['recommendations'],
      };
    } catch (e) {
      print('Error during fish detection: $e');
      rethrow;
    }
  }

  /// Determine feed stage and recommendations based on representative size.
  /// Note: this does not directly measure fish length from pixels.
  Map<String, dynamic> _getFeedStageInfo(double size) {
    String stage;
    int stageNumber;
    String sizeRangeCm;
    String weightRangeG;
    String feedType;
    String feedAmount;
    String feedFrequency;
    String nextStage;
    int daysToNextStage;
    List<String> recommendations;

    if (size < 2.5) {
      // Fry stage (0-2.5 cm)
      stage = 'Fry';
      stageNumber = 1;
      sizeRangeCm = '0-2.5 cm';
      weightRangeG = '< 5 g';
      feedType = 'Powder / Crumble (high protein)';
      feedAmount = '10-15% body weight';
      feedFrequency = '4-6 times daily';
      nextStage = 'Booster';
      daysToNextStage = 14;
      recommendations = [
        'Fish is in early fry stage',
        'Feed frequently with small amounts',
        'Maintain water temperature at 28-30°C',
        'Monitor water quality closely',
        'Expected to reach booster stage in 2 weeks',
      ];
    } else if (size < 5.0) {
      // Booster stage (2.5-5 cm)
      stage = 'Booster';
      stageNumber = 2;
      sizeRangeCm = '2.5-5 cm';
      weightRangeG = '5-20 g';
      feedType = 'Crumble / Micro-pellet';
      feedAmount = '8-10% body weight';
      feedFrequency = '3-4 times daily';
      nextStage = 'Starter';
      daysToNextStage = 21;
      recommendations = [
        'Fish is in booster stage',
        'Increase feeding portions gradually',
        'Continue monitoring water quality',
        'Growth rate should be rapid at this stage',
        'Expected to reach starter stage in 3 weeks',
      ];
    } else if (size < 10.0) {
      // Starter stage (5-10 cm)
      stage = 'Starter';
      stageNumber = 3;
      sizeRangeCm = '5-10 cm';
      weightRangeG = '20-80 g';
      feedType = 'Small pellets (1-2 mm)';
      feedAmount = '5-7% body weight';
      feedFrequency = '2-3 times daily';
      nextStage = 'Grower';
      daysToNextStage = 28;
      recommendations = [
        'Fish is in starter stage',
        'Maintain consistent feeding schedule',
        'Monitor for any signs of disease',
        'Ensure adequate pond aeration',
        'Expected to reach grower stage in 4 weeks',
      ];
    } else if (size < 20.0) {
      // Grower stage (10-20 cm)
      stage = 'Grower';
      stageNumber = 4;
      sizeRangeCm = '10-20 cm';
      weightRangeG = '80-250 g';
      feedType = 'Grower pellets (3-4 mm)';
      feedAmount = '3-5% body weight';
      feedFrequency = '2-3 times daily';
      nextStage = 'Finisher';
      daysToNextStage = 35;
      recommendations = [
        'Fish is in optimal growth stage',
        'Continue current feeding schedule',
        'Monitor water quality daily',
        'Growth rate should be steady',
        'Expected to reach finisher stage in 5 weeks',
      ];
    } else {
      // Finisher stage (20+ cm)
      stage = 'Finisher';
      stageNumber = 5;
      sizeRangeCm = '20+ cm';
      weightRangeG = '250 g+';
      feedType = 'Larger pellets (4-6 mm)';
      feedAmount = '2-3% body weight';
      feedFrequency = '2 times daily';
      nextStage = 'Harvest Ready';
      daysToNextStage = 21;
      recommendations = [
        'Fish is approaching harvest size',
        'Reduce feeding rate gradually',
        'Monitor market prices',
        'Plan harvest logistics',
        'Fish will be ready for harvest in 3 weeks',
      ];
    }

    return {
      'stage': stage,
      'stageNumber': stageNumber,
      'representativeSizeCm': size,
      'sizeRangeCm': sizeRangeCm,
      'weightRangeG': weightRangeG,
      'sizeMode': 'stage_representative_range',
      'feedType': feedType,
      'feedAmount': feedAmount,
      'feedFrequency': feedFrequency,
      'nextStage': nextStage,
      'daysToNextStage': daysToNextStage,
      'recommendations': recommendations,
    };
  }

  /// Run inference on a single image (from decoded img.Image) without file I/O
  Map<String, dynamic> _classifyImage(img.Image image) {
    if (!_isModelLoaded || _interpreter == null) {
      throw Exception('Model not loaded. Call loadModel() first.');
    }

    var input = _preprocessImage(image);
    var output = List.filled(numClasses, 0.0).reshape([1, numClasses]);
    _interpreter!.run(input, output);

    List<double> scores = List<double>.from(output[0]);
    int detectedClass = 0;
    double maxScore = scores[0];
    for (int i = 1; i < scores.length; i++) {
      if (scores[i] > maxScore) {
        maxScore = scores[i];
        detectedClass = i;
      }
    }

    return {
      'classIndex': detectedClass,
      'confidence': maxScore,
      'scores': scores,
    };
  }

  Map<String, dynamic> _classifyImageWithRotationSearch(
    img.Image image,
    List<int> rotationAngles,
  ) {
    Map<String, dynamic>? bestResult;

    for (final angle in rotationAngles) {
      final img.Image candidate;
      switch (angle % 360) {
        case 90:
          candidate = img.copyRotate(image, angle: 90);
          break;
        case 180:
          candidate = img.copyRotate(image, angle: 180);
          break;
        case 270:
          candidate = img.copyRotate(image, angle: 270);
          break;
        default:
          candidate = image;
          break;
      }

      final result = _classifyImage(candidate);
      if (bestResult == null ||
          (result['confidence'] as double) >
              (bestResult['confidence'] as double)) {
        bestResult = {
          ...result,
          'rotationDegrees': angle % 360,
        };
      }
    }

    return bestResult!;
  }

  /// Analyze multiple frames extracted from a video and aggregate results.
  /// [framePaths] is a list of image file paths (frames extracted from video).
  /// Returns the best aggregated result using majority voting + confidence.
  Future<Map<String, dynamic>> detectFishFromFrames(List<String> framePaths) async {
    if (!_isModelLoaded || _interpreter == null) {
      throw Exception('Model not loaded. Call loadModel() first.');
    }

    if (framePaths.isEmpty) {
      throw Exception('No frames provided for analysis.');
    }

    // Vote counters & confidence accumulators per class
    List<int> voteCounts = List.filled(numClasses, 0);
    List<double> confidenceSums = List.filled(numClasses, 0.0);
    int totalAnalyzed = 0;
    int bestFrameIndex = 0;
    double bestFrameConfidence = 0.0;
    int bestFrameClass = 0;

    for (int i = 0; i < framePaths.length; i++) {
      try {
        File imageFile = File(framePaths[i]);
        Uint8List imageBytes = await imageFile.readAsBytes();
        img.Image? image = img.decodeImage(imageBytes);

        if (image == null) continue;

        // Fix EXIF orientation for video frame thumbnails
        image = img.bakeOrientation(image);

        final result = _classifyImageWithRotationSearch(image, const [0, 90]);
        int classIdx = result['classIndex'];
        double conf = result['confidence'];

        voteCounts[classIdx]++;
        confidenceSums[classIdx] += conf;
        totalAnalyzed++;

        if (conf > bestFrameConfidence) {
          bestFrameConfidence = conf;
          bestFrameIndex = i;
          bestFrameClass = classIdx;
        }

        print('Frame $i: ${classLabels[classIdx]} (${(conf * 100).toStringAsFixed(1)}%)');
      } catch (e) {
        print('Error analyzing frame $i: $e');
        continue;
      }
    }

    if (totalAnalyzed == 0) {
      throw Exception('Failed to analyze any frames from the video.');
    }

    // Find class with most votes; break ties by average confidence
    int winningClass = 0;
    int maxVotes = voteCounts[0];
    double maxAvgConf = voteCounts[0] > 0 ? confidenceSums[0] / voteCounts[0] : 0;

    for (int i = 1; i < numClasses; i++) {
      double avgConf = voteCounts[i] > 0 ? confidenceSums[i] / voteCounts[i] : 0;
      if (voteCounts[i] > maxVotes ||
          (voteCounts[i] == maxVotes && avgConf > maxAvgConf)) {
        winningClass = i;
        maxVotes = voteCounts[i];
        maxAvgConf = avgConf;
      }
    }

    double confidence = maxAvgConf * 100;
    double predictedSize = classSizes[winningClass];
    String detectedLabel = classLabels[winningClass];

    print('--- Video Analysis Summary ---');
    print('Frames analyzed: $totalAnalyzed / ${framePaths.length}');
    for (int i = 0; i < numClasses; i++) {
      double avg = voteCounts[i] > 0 ? (confidenceSums[i] / voteCounts[i]) * 100 : 0;
      print('  ${classLabels[i]}: ${voteCounts[i]} votes, avg ${avg.toStringAsFixed(1)}%');
    }
    print('Winner: $detectedLabel (${confidence.toStringAsFixed(1)}%)');
    print('Best single frame: #$bestFrameIndex → ${classLabels[bestFrameClass]} '
        '(${(bestFrameConfidence * 100).toStringAsFixed(1)}%)');

    Map<String, dynamic> feedInfo = _getFeedStageInfo(predictedSize);

    return {
      'size': predictedSize,
      'representativeSizeCm': feedInfo['representativeSizeCm'],
      'sizeRangeCm': feedInfo['sizeRangeCm'],
      'weightRangeG': feedInfo['weightRangeG'],
      'sizeMode': feedInfo['sizeMode'],
      'confidence': double.parse(confidence.toStringAsFixed(1)),
      'detectedClass': detectedLabel,
      'stage': feedInfo['stage'],
      'stageNumber': feedInfo['stageNumber'],
      'feedType': feedInfo['feedType'],
      'feedAmount': feedInfo['feedAmount'],
      'feedFrequency': feedInfo['feedFrequency'],
      'nextStage': feedInfo['nextStage'],
      'daysToNextStage': feedInfo['daysToNextStage'],
      'recommendations': feedInfo['recommendations'],
      'framesAnalyzed': totalAnalyzed,
      'totalFrames': framePaths.length,
      'bestFramePath': framePaths[bestFrameIndex],
      'voteSummary': {
        for (int i = 0; i < numClasses; i++)
          classLabels[i]: {
            'votes': voteCounts[i],
            'avgConfidence': voteCounts[i] > 0
                ? double.parse(((confidenceSums[i] / voteCounts[i]) * 100).toStringAsFixed(1))
                : 0.0,
          },
      },
    };
  }

  /// Clean up resources
  void dispose() {
    // Keep shared interpreter alive for fast subsequent scans.
    _interpreter = null;
    _isModelLoaded = false;
  }

  /// Optional hard cleanup for app shutdown/testing.
  static void disposeSharedModel() {
    _sharedInterpreter?.close();
    _sharedInterpreter = null;
    _sharedLoadFuture = null;
  }
}