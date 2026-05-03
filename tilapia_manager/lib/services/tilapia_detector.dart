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
  static const double confidenceThreshold = 60.0; // below this = low quality
  static const double fryBoosterTieGap = 0.10;
  static const double fryBoosterMinFryScore = 0.22;
  static const double softFryBoosterGap = 0.16;
  static const double softFryBoosterMinFryScore = 0.18;
  static const double focusedFryBoosterMargin = 0.08;
  static const double relaxedFryConfidenceThreshold = 45.0;
  static const double relaxedGrowerConfidenceThreshold = 50.0;
  static const double relaxedTopGapThreshold = 0.08;
  static const double lowLightLumaThreshold = 78.0;
  static const double veryLowLightLumaThreshold = 60.0;
  static const double tinyFishLengthRatioUpperBound = 0.32;
  static const double closeFishLengthRatioLowerBound = 0.36;
  static const double fryLengthRatioUpperBound = 0.24;
  static const double fryAreaRatioUpperBound = 0.040;
  static const double forcedFryLengthRatioUpperBound = 0.18;
  static const double forcedFryAreaRatioUpperBound = 0.018;
  static const double minimumFryScoreForOverride = 0.18;
  static const double calibratedFryLengthRatioUpperBound = 0.26;
  static const double calibratedFryAreaRatioUpperBound = 0.020;
  static const double calibratedBoosterConfidenceUpperBound = 0.90;
  static const double calibratedFryScoreFloor = 0.10;

  // Fallback labels for legacy 5-class stage models.
  static const List<String> _defaultClassLabels = [
    'Booster', // index 0 (alphabetical)
    'Finisher', // index 1
    'Fry', // index 2
    'Grower', // index 3
    'Starter', // index 4
  ];

  static const Map<String, double> _representativeSizeByStage = {
    'booster': 3.0,
    'finisher': 25.0,
    'fry': 1.0,
    'grower': 15.0,
    'starter': 7.0,
  };

  List<String> _classLabels = List<String>.from(_defaultClassLabels);

  int get _numClasses => _classLabels.length;

  Future<Map<String, dynamic>?> _loadModelMetadata() async {
    if (_sharedModelMetadata != null) {
      return _sharedModelMetadata;
    }

    try {
      _sharedMetadataLoadFuture ??= () async {
        final raw = await rootBundle.loadString(
          'assets/model/tilapia_metadata.json',
        );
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

  Future<void> _syncRuntimeClassLabels() async {
    final outputClasses = _outputClassCount();
    final metadata = await _loadModelMetadata();
    List<String>? metadataClassNames;
    if (metadata != null) {
      final version = metadata['model_version'];
      final date = metadata['training_date_utc'];
      final runtimeContract = metadata['runtime_contract'];
      print('Model metadata loaded. version=$version date=$date');
      final dataset = metadata['dataset'];
      if (dataset is Map && dataset['class_names'] is List) {
        metadataClassNames = (dataset['class_names'] as List)
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
      if (runtimeContract is Map) {
        final threshold = runtimeContract['confidence_threshold_percent'];
        print('Metadata threshold: $threshold');
      }
    }

    if (metadataClassNames != null &&
        metadataClassNames.isNotEmpty &&
        metadataClassNames.length == outputClasses) {
      _classLabels = metadataClassNames;
    } else if (_defaultClassLabels.length == outputClasses) {
      _classLabels = List<String>.from(_defaultClassLabels);
    } else if (outputClasses == _defaultClassLabels.length + 1) {
      _classLabels = [..._defaultClassLabels, 'Unknown'];
    } else {
      _classLabels = List<String>.generate(
        outputClasses,
        (index) => 'Class_$index',
      );
    }
    print('Runtime class labels: $_classLabels');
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
        await _syncRuntimeClassLabels();
        print('TFLite model reused from cache');
        return;
      }

      _sharedLoadFuture ??= Interpreter.fromAsset(
        'assets/model/tilapia.tflite',
      );
      _sharedInterpreter = await _sharedLoadFuture;
      _sharedLoadFuture = null;

      _interpreter = _sharedInterpreter;
      _isModelLoaded = true;
      print('TFLite model loaded successfully');
      print('Model input shape: ${_interpreter?.getInputTensors()}');
      print('Model output shape: ${_interpreter?.getOutputTensors()}');
      await _syncRuntimeClassLabels();
    } catch (e) {
      _sharedLoadFuture = null;
      print('Error loading TFLite model: $e');
      _isModelLoaded = false;
      rethrow;
    }
  }

  /// Check if model is loaded
  bool get isModelLoaded => _isModelLoaded;

  String _normalizeLabel(String value) {
    return value.trim().toLowerCase().replaceAll('-', ' ');
  }

  int _classIndex(String label) {
    final target = _normalizeLabel(label);
    for (int i = 0; i < _classLabels.length; i++) {
      if (_normalizeLabel(_classLabels[i]) == target) {
        return i;
      }
    }
    return -1;
  }

  bool _isUnknownLikeLabel(String label) {
    final normalized = _normalizeLabel(label);
    return normalized == 'unknown' ||
        normalized == 'non tilapia' ||
        normalized == 'nontilapia' ||
        normalized == 'not tilapia' ||
        normalized == 'other';
  }

  double _representativeSizeForLabel(String label) {
    return _representativeSizeByStage[_normalizeLabel(label)] ?? 0.0;
  }

  int _outputClassCount() {
    final shape = _interpreter!.getOutputTensors().first.shape;
    if (shape.isNotEmpty) {
      return shape.last;
    }
    return _numClasses;
  }

  /// Preprocess image for model input (EfficientNet preprocessing)
  List<List<List<List<double>>>> _preprocessImage(
    img.Image image, {
    double cropScale = 1.0,
    double anchorX = 0.5,
    double anchorY = 0.5,
    bool preserveFullBody = false,
  }) {
    img.Image workingImage = image;
    if (preserveFullBody && image.height > image.width * 1.2) {
      final int squareSize = image.height;
      final padded = img.Image(width: squareSize, height: squareSize);
      img.compositeImage(
        padded,
        image,
        dstX: ((squareSize - image.width) / 2).round(),
        dstY: 0,
      );
      workingImage = padded;
    }

    // Center-crop to square before resizing to avoid aspect-ratio distortion.
    // Without this, portrait and landscape images get stretched differently,
    // causing orientation-dependent classification results.
    final int baseCropSize = workingImage.width < workingImage.height
        ? workingImage.width
        : workingImage.height;
    final int cropSize = (baseCropSize * cropScale).round().clamp(
      1,
      baseCropSize,
    );
    final int maxOffsetX = workingImage.width - cropSize;
    final int maxOffsetY = workingImage.height - cropSize;
    final int offsetX = (maxOffsetX * anchorX).round().clamp(0, maxOffsetX);
    final int offsetY = (maxOffsetY * anchorY).round().clamp(0, maxOffsetY);
    img.Image croppedImage = img.copyCrop(
      workingImage,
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
        (y) => List.generate(inputSize, (x) {
          final pixel = resizedImage.getPixel(x, y);
          double r = pixel.r.toDouble();
          double g = pixel.g.toDouble();
          double b = pixel.b.toDouble();
          return [r, g, b];
        }),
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

      final ambientLuma = _estimateLuma(image);
      final morphology = _estimateFishMorphology(image);
      final double lengthRatio = morphology['lengthRatio'] as double;
      final double areaRatio = morphology['areaRatio'] as double;
      final bool hasValidMorphology = morphology['isValid'] == true;
      final double fishCenterXNorm = morphology['centerXNorm'] as double;
      final double fishCenterYNorm = morphology['centerYNorm'] as double;
      final bool tinyFishProfile =
          hasValidMorphology && lengthRatio <= tinyFishLengthRatioUpperBound;
      final bool closeFishProfile =
          hasValidMorphology && lengthRatio >= closeFishLengthRatioLowerBound;
      List<double>? focusedScoresForDecision;

      final List<double> baseCropScales = closeFishProfile
          ? const [1.0]
          : (tinyFishProfile ? const [1.0, 0.92, 0.85] : const [1.0, 0.95]);
      final bool includeCornerCropsForZoom =
          tinyFishProfile && !closeFishProfile;

      // Small-object robustness: average predictions across rotations and
      // light zoom crops to reduce Fry/Booster flip-flopping.
      final baseClassification = _classifyImageWithAugmentation(
        image,
        rotationAngles: const [0, 90],
        cropScales: baseCropScales,
        includeCornerCropsForZoom: includeCornerCropsForZoom,
        preserveFullBody: closeFishProfile,
      );

      Map<String, dynamic> classification = baseClassification;
      if (ambientLuma < lowLightLumaThreshold) {
        final enhancedImage = _enhanceLowLight(image);
        final enhancedClassification = _classifyImageWithAugmentation(
          enhancedImage,
          rotationAngles: const [0, 90],
          cropScales: baseCropScales,
          includeCornerCropsForZoom: includeCornerCropsForZoom,
          preserveFullBody: closeFishProfile,
        );

        final baseScores = List<double>.from(
          baseClassification['scores'] as List<double>,
        );
        final enhancedScores = List<double>.from(
          enhancedClassification['scores'] as List<double>,
        );
        final blendedScores = List<double>.generate(
          _numClasses,
          (i) => (baseScores[i] * 0.4) + (enhancedScores[i] * 0.6),
        );
        classification = _buildClassificationFromScores(blendedScores);
      }

      if (tinyFishProfile) {
        final focusScale = (lengthRatio * 2.5).clamp(0.55, 0.78);
        final focusedClassification = _classifyFocusedObject(
          image,
          centerXNorm: fishCenterXNorm,
          centerYNorm: fishCenterYNorm,
          cropScale: focusScale,
        );
        final focusedScores = List<double>.from(
          focusedClassification['scores'] as List<double>,
        );
        focusedScoresForDecision = focusedScores;
        final baseScores = List<double>.from(
          classification['scores'] as List<double>,
        );
        final double focusWeight;
        if (lengthRatio <= 0.16) {
          focusWeight = 0.40;
        } else if (lengthRatio <= 0.24) {
          focusWeight = 0.30;
        } else {
          focusWeight = 0.20;
        }
        final mergedScores = List<double>.generate(
          _numClasses,
          (i) =>
              (baseScores[i] * (1 - focusWeight)) +
              (focusedScores[i] * focusWeight),
        );
        classification = _buildClassificationFromScores(mergedScores);
      }

      final List<double> scores = List<double>.from(
        classification['scores'] as List<double>,
      );
      final List<double> rawScores = List<double>.from(scores);
      final boosterClassIndex = _classIndex('Booster');
      final fryClassIndex = _classIndex('Fry');
      final growerClassIndex = _classIndex('Grower');
      final starterClassIndex = _classIndex('Starter');
      final unknownClassIndex = _classIndex('Unknown');
      final double rawFryScore = fryClassIndex >= 0
          ? rawScores[fryClassIndex]
          : 0.0;
      final double rawBoosterScore = boosterClassIndex >= 0
          ? rawScores[boosterClassIndex]
          : 0.0;
      final double rawStarterScore = starterClassIndex >= 0
          ? rawScores[starterClassIndex]
          : 0.0;
      int detectedClass = classification['classIndex'] as int;
      double maxScore = classification['confidence'] as double;
      final double originalTopScore = maxScore;
      final int secondClass = classification['secondClassIndex'] as int;
      final double secondScore = classification['secondConfidence'] as double;
      final double topGap = maxScore - secondScore;
      String overrideRule = 'none';

      // If Booster and Fry are very close, favor Fry slightly to improve
      // small-fish recall in borderline cases.
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          secondClass == fryClassIndex &&
          topGap <= fryBoosterTieGap &&
          secondScore >= fryBoosterMinFryScore) {
        detectedClass = fryClassIndex;
        maxScore = secondScore;
        overrideRule = 'close_booster_fry_gap';
      }

      // Under low light, booster/fry boundaries are noisy. Prefer Fry when
      // the two classes are close to avoid systematic Booster bias.
      if (ambientLuma < lowLightLumaThreshold &&
          boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          secondClass == fryClassIndex &&
          topGap <= 0.14) {
        detectedClass = fryClassIndex;
        maxScore = secondScore;
        overrideRule = 'low_light_booster_fry_guard';
      }

      // Broader tie-break for Booster/Fry confusion, but only when there is
      // additional evidence (dim scene or focused crop prefers Fry).
      final bool focusedSuggestsFry =
          focusedScoresForDecision != null &&
          boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          (focusedScoresForDecision[fryClassIndex] -
                  focusedScoresForDecision[boosterClassIndex]) >=
              focusedFryBoosterMargin;
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          secondClass == fryClassIndex &&
          topGap <= softFryBoosterGap &&
          secondScore >= softFryBoosterMinFryScore &&
          (ambientLuma < (lowLightLumaThreshold + 8) || focusedSuggestsFry)) {
        detectedClass = fryClassIndex;
        maxScore = secondScore;
        overrideRule = 'soft_booster_fry_gap';
      }

      final bool morphologySuggestsFry =
          hasValidMorphology &&
          lengthRatio <= fryLengthRatioUpperBound &&
          areaRatio <= fryAreaRatioUpperBound;

      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          morphologySuggestsFry &&
          rawFryScore >= minimumFryScoreForOverride &&
          (topGap < 0.55 || maxScore < 0.985)) {
        detectedClass = fryClassIndex;
        maxScore = (rawFryScore + rawBoosterScore) / 2;
        overrideRule = 'morphology_suggests_fry';
      }

      final bool morphologyStronglySuggestsFry =
          hasValidMorphology &&
          lengthRatio <= forcedFryLengthRatioUpperBound &&
          areaRatio <= forcedFryAreaRatioUpperBound;
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          morphologyStronglySuggestsFry) {
        detectedClass = fryClassIndex;
        maxScore = rawFryScore;
        overrideRule = 'morphology_strong_fry';
      }

      // Calibration from field diagnostics: for very small fish profiles,
      // Booster can dominate despite visible fry morphology.
      final bool morphologyCalibratedFry =
          hasValidMorphology &&
          lengthRatio <= calibratedFryLengthRatioUpperBound &&
          areaRatio <= calibratedFryAreaRatioUpperBound;
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          morphologyCalibratedFry &&
          maxScore <= calibratedBoosterConfidenceUpperBound &&
          rawFryScore >= calibratedFryScoreFloor) {
        detectedClass = fryClassIndex;
        maxScore = (rawFryScore + rawBoosterScore) / 2;
        overrideRule = 'morphology_calibrated_fry';
      }

      // If focused tiny-object crop strongly favors Fry, use it as a final
      // disambiguation signal against Booster.
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          focusedSuggestsFry &&
          rawFryScore >= softFryBoosterMinFryScore) {
        detectedClass = fryClassIndex;
        final focusedFryScore = focusedScoresForDecision[fryClassIndex];
        maxScore = focusedFryScore > rawFryScore
            ? focusedFryScore
            : rawFryScore;
        overrideRule = 'focused_fry_disambiguation';
      }

      final bool normalDistanceFryProfile =
          hasValidMorphology &&
          lengthRatio > tinyFishLengthRatioUpperBound &&
          lengthRatio <= 0.34 &&
          areaRatio <= 0.08;
      if (boosterClassIndex >= 0 &&
          fryClassIndex >= 0 &&
          detectedClass == boosterClassIndex &&
          normalDistanceFryProfile &&
          rawFryScore >= 0.25 &&
          rawBoosterScore < 0.80) {
        detectedClass = fryClassIndex;
        maxScore = (rawFryScore + rawBoosterScore) / 2;
        overrideRule = 'normal_distance_fry_rescue';
      }

      if (closeFishProfile &&
          growerClassIndex >= 0 &&
          starterClassIndex >= 0 &&
          detectedClass == growerClassIndex &&
          secondClass == starterClassIndex &&
          topGap <= 0.20 &&
          rawStarterScore >= 0.25) {
        detectedClass = starterClassIndex;
        maxScore = rawStarterScore;
        overrideRule = 'close_grower_starter_guard';
      }

      double confidence = maxScore * 100;
      final String detectedLabel = _classLabels[detectedClass];
      final double predictedSize = _representativeSizeForLabel(detectedLabel);
      final bool isExplicitUnknownClass =
          (unknownClassIndex >= 0 && detectedClass == unknownClassIndex) ||
          _isUnknownLikeLabel(detectedLabel);

      final bool acceptedByMorphologyOverride = overrideRule.startsWith(
        'morphology_',
      );
      final bool acceptedByBoosterFryOverride =
          overrideRule == 'close_booster_fry_gap' ||
          overrideRule == 'low_light_booster_fry_guard' ||
          overrideRule == 'soft_booster_fry_gap' ||
          overrideRule == 'focused_fry_disambiguation';
      final bool acceptedByCloseUpGuard =
          overrideRule == 'close_grower_starter_guard' ||
          overrideRule == 'normal_distance_fry_rescue';

      print('Detected class: $detectedLabel (index: $detectedClass)');
      print('Confidence: ${confidence.toStringAsFixed(1)}%');
      print('All scores: $scores');
      print(
        'Scale profile: tiny=$tinyFishProfile close=$closeFishProfile '
        'scales=$baseCropScales cornerZoom=$includeCornerCropsForZoom '
        'focused=${focusedScoresForDecision != null} '
        'Diagnostics: luma=${ambientLuma.toStringAsFixed(1)} '
        'lenRatio=${lengthRatio.toStringAsFixed(4)} '
        'areaRatio=${areaRatio.toStringAsFixed(4)} '
        'topGap=${topGap.toStringAsFixed(4)} '
        'originalTop=${originalTopScore.toStringAsFixed(4)} '
        'booster=${rawBoosterScore.toStringAsFixed(4)} '
        'fry=${rawFryScore.toStringAsFixed(4)} '
        'starter=${rawStarterScore.toStringAsFixed(4)} '
        'override=$overrideRule',
      );

      final bool hasStrongSeparation = topGap >= relaxedTopGapThreshold;
      final bool acceptedByRelaxedFryRule =
          fryClassIndex >= 0 &&
          detectedClass == fryClassIndex &&
          confidence >= relaxedFryConfidenceThreshold &&
          hasStrongSeparation;
      final bool acceptedByRelaxedGrowerRule =
          growerClassIndex >= 0 &&
          detectedClass == growerClassIndex &&
          confidence >= relaxedGrowerConfidenceThreshold &&
          hasStrongSeparation;
      final bool acceptedByDefaultRule = confidence >= confidenceThreshold;
      final bool isAccepted =
          acceptedByDefaultRule ||
          acceptedByMorphologyOverride ||
          acceptedByBoosterFryOverride ||
          acceptedByCloseUpGuard ||
          acceptedByRelaxedFryRule ||
          acceptedByRelaxedGrowerRule;

      // Very dark shots with weak class separation should be recaptured.
      final bool rejectForVeryLowLight =
          ambientLuma < veryLowLightLumaThreshold && topGap < 0.10;

      if (isExplicitUnknownClass) {
        return {
          'isLowConfidence': true,
          'confidence': double.parse(confidence.toStringAsFixed(1)),
          'allScores': scores,
          'topGap': double.parse(topGap.toStringAsFixed(4)),
          'ambientLuma': double.parse(ambientLuma.toStringAsFixed(1)),
          'fishLengthRatio': double.parse(lengthRatio.toStringAsFixed(4)),
          'fishAreaRatio': double.parse(areaRatio.toStringAsFixed(4)),
          'fishCenterXNorm': double.parse(fishCenterXNorm.toStringAsFixed(4)),
          'fishCenterYNorm': double.parse(fishCenterYNorm.toStringAsFixed(4)),
          'overrideRule': overrideRule,
          'classifierScope': 'tilapia_stage_with_unknown_class',
          'uncertaintyPolicy': 'reject_when_unknown_class_is_top_prediction',
          'uncertaintyReason': 'explicit_non_tilapia_class_detected',
          'detectedClass': detectedLabel,
        };
      }

      if (predictedSize <= 0) {
        return {
          'isLowConfidence': true,
          'confidence': double.parse(confidence.toStringAsFixed(1)),
          'allScores': scores,
          'topGap': double.parse(topGap.toStringAsFixed(4)),
          'ambientLuma': double.parse(ambientLuma.toStringAsFixed(1)),
          'fishLengthRatio': double.parse(lengthRatio.toStringAsFixed(4)),
          'fishAreaRatio': double.parse(areaRatio.toStringAsFixed(4)),
          'fishCenterXNorm': double.parse(fishCenterXNorm.toStringAsFixed(4)),
          'fishCenterYNorm': double.parse(fishCenterYNorm.toStringAsFixed(4)),
          'overrideRule': overrideRule,
          'classifierScope': 'tilapia_stage_classifier_unmapped_labels',
          'uncertaintyPolicy': 'reject_when_stage_label_is_unmapped',
          'uncertaintyReason': 'unmapped_stage_label',
          'detectedClass': detectedLabel,
        };
      }

      // Low confidence means uncertain classification for this stage model.
      if (!isAccepted || rejectForVeryLowLight) {
        return {
          'isLowConfidence': true,
          'confidence': double.parse(confidence.toStringAsFixed(1)),
          'allScores': scores,
          'topGap': double.parse(topGap.toStringAsFixed(4)),
          'ambientLuma': double.parse(ambientLuma.toStringAsFixed(1)),
          'fishLengthRatio': double.parse(lengthRatio.toStringAsFixed(4)),
          'fishAreaRatio': double.parse(areaRatio.toStringAsFixed(4)),
          'fishCenterXNorm': double.parse(fishCenterXNorm.toStringAsFixed(4)),
          'fishCenterYNorm': double.parse(fishCenterYNorm.toStringAsFixed(4)),
          'overrideRule': overrideRule,
          'classifierScope': unknownClassIndex >= 0
              ? 'tilapia_stage_with_unknown_class'
              : 'tilapia_stage_5_class',
          'uncertaintyPolicy':
              'accept_if_confidence_gte_${confidenceThreshold.toStringAsFixed(0)}_or_heuristic_fry_overrides_or_relaxed_fry_grower_with_gap_and_not_very_dark',
          'uncertaintyReason': rejectForVeryLowLight
              ? 'very_low_light_and_weak_class_separation'
              : 'low_confidence_no_explicit_non_tilapia_class',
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
        'classifierScope': unknownClassIndex >= 0
            ? 'tilapia_stage_with_unknown_class'
            : 'tilapia_stage_5_class',
        'uncertaintyPolicy':
            'accept_if_confidence_gte_${confidenceThreshold.toStringAsFixed(0)}_or_heuristic_fry_overrides_or_relaxed_fry_grower_with_gap',
        'acceptedByRule': acceptedByDefaultRule
            ? 'default'
            : (acceptedByMorphologyOverride ||
                      acceptedByBoosterFryOverride ||
                      acceptedByCloseUpGuard
                  ? overrideRule
                  : (acceptedByRelaxedFryRule
                        ? 'relaxed_fry'
                        : 'relaxed_grower')),
        'ambientLuma': double.parse(ambientLuma.toStringAsFixed(1)),
        'fishLengthRatio': double.parse(lengthRatio.toStringAsFixed(4)),
        'fishAreaRatio': double.parse(areaRatio.toStringAsFixed(4)),
        'fishCenterXNorm': double.parse(fishCenterXNorm.toStringAsFixed(4)),
        'fishCenterYNorm': double.parse(fishCenterYNorm.toStringAsFixed(4)),
        'overrideRule': overrideRule,
        'detectedClass': detectedLabel,
        'allScores': scores,
        'topGap': double.parse(topGap.toStringAsFixed(4)),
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
      feedType = 'Fry-mash';
      feedAmount = '10-15% body weight';
      feedFrequency = '2-3 times daily';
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
      feedType = 'Booster feed';
      feedAmount = '8-10% body weight';
      feedFrequency = '2-3 times daily';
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
      feedType = 'Starter Feed';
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
      feedType = 'Grower Feeds';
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
      feedType = 'Finisher Feeds';
      feedAmount = '2-3% body weight';
      feedFrequency = '2-3 times daily';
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
  Map<String, dynamic> _classifyImage(
    img.Image image, {
    double cropScale = 1.0,
    double anchorX = 0.5,
    double anchorY = 0.5,
    bool preserveFullBody = false,
  }) {
    if (!_isModelLoaded || _interpreter == null) {
      throw Exception('Model not loaded. Call loadModel() first.');
    }

    var input = _preprocessImage(
      image,
      cropScale: cropScale,
      anchorX: anchorX,
      anchorY: anchorY,
      preserveFullBody: preserveFullBody,
    );
    var output = List.filled(_numClasses, 0.0).reshape([1, _numClasses]);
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

  Map<String, dynamic> _classifyImageWithAugmentation(
    img.Image image, {
    required List<int> rotationAngles,
    required List<double> cropScales,
    bool includeCornerCropsForZoom = false,
    bool preserveFullBody = false,
  }) {
    final List<double> scoreSums = List<double>.filled(_numClasses, 0);
    int sampleCount = 0;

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

      for (final scale in cropScales) {
        final result = _classifyImage(
          candidate,
          cropScale: scale,
          anchorX: 0.5,
          anchorY: 0.5,
          preserveFullBody: preserveFullBody,
        );
        final scores = List<double>.from(result['scores'] as List<double>);
        for (int i = 0; i < _numClasses; i++) {
          scoreSums[i] += scores[i];
        }
        sampleCount++;

        if (includeCornerCropsForZoom && scale < 1.0) {
          final corners = const [(0.0, 0.0), (1.0, 1.0)];
          for (final (x, y) in corners) {
            final cornerResult = _classifyImage(
              candidate,
              cropScale: scale,
              anchorX: x,
              anchorY: y,
              preserveFullBody: preserveFullBody,
            );
            final cornerScores = List<double>.from(
              cornerResult['scores'] as List<double>,
            );
            for (int i = 0; i < _numClasses; i++) {
              scoreSums[i] += cornerScores[i];
            }
            sampleCount++;
          }
        }
      }
    }

    if (sampleCount == 0) {
      throw Exception('No augmented samples were generated.');
    }

    final averagedScores = scoreSums
        .map((s) => s / sampleCount)
        .toList(growable: false);

    final result = _buildClassificationFromScores(averagedScores);
    return {...result, 'sampleCount': sampleCount};
  }

  Map<String, dynamic> _buildClassificationFromScores(List<double> scores) {
    int first = 0;
    int second = 0;
    double firstScore = scores[0];
    double secondScore = -1;
    for (int i = 1; i < scores.length; i++) {
      final value = scores[i];
      if (value > firstScore) {
        second = first;
        secondScore = firstScore;
        first = i;
        firstScore = value;
      } else if (value > secondScore) {
        second = i;
        secondScore = value;
      }
    }

    if (secondScore < 0) {
      second = first;
      secondScore = firstScore;
    }

    return {
      'classIndex': first,
      'confidence': firstScore,
      'secondClassIndex': second,
      'secondConfidence': secondScore,
      'scores': scores,
    };
  }

  Map<String, dynamic> _classifyFocusedObject(
    img.Image image, {
    required double centerXNorm,
    required double centerYNorm,
    required double cropScale,
  }) {
    final List<double> scoreSums = List<double>.filled(_numClasses, 0);
    int sampleCount = 0;

    final scales = [cropScale, (cropScale * 0.94).clamp(0.40, 1.0)];
    for (final scale in scales) {
      final result = _classifyImage(
        image,
        cropScale: scale,
        anchorX: centerXNorm,
        anchorY: centerYNorm,
      );
      final scores = List<double>.from(result['scores'] as List<double>);
      for (int i = 0; i < _numClasses; i++) {
        scoreSums[i] += scores[i];
      }
      sampleCount++;
    }

    final averagedScores = scoreSums
        .map((s) => s / sampleCount)
        .toList(growable: false);
    return _buildClassificationFromScores(averagedScores);
  }

  double _estimateLuma(img.Image image) {
    final resized = img.copyResize(
      image,
      width: 64,
      height: 64,
      interpolation: img.Interpolation.average,
    );

    double sum = 0;
    for (int y = 0; y < resized.height; y++) {
      for (int x = 0; x < resized.width; x++) {
        final p = resized.getPixel(x, y);
        final luma = (0.2126 * p.r) + (0.7152 * p.g) + (0.0722 * p.b);
        sum += luma;
      }
    }

    return sum / (resized.width * resized.height);
  }

  Map<String, dynamic> _estimateFishMorphology(img.Image image) {
    final resized = img.copyResize(
      image,
      width: 160,
      height: 160,
      interpolation: img.Interpolation.linear,
    );

    final int w = resized.width;
    final int h = resized.height;
    final int totalPixels = w * h;

    double lumaSum = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final p = resized.getPixel(x, y);
        lumaSum += (0.2126 * p.r) + (0.7152 * p.g) + (0.0722 * p.b);
      }
    }

    final double meanLuma = lumaSum / totalPixels;
    final double darkThreshold = (meanLuma * 0.72).clamp(30, 195).toDouble();

    final visited = List<bool>.filled(totalPixels, false);
    int bestArea = 0;
    int bestMinX = 0;
    int bestMaxX = 0;
    int bestMinY = 0;
    int bestMaxY = 0;

    int index(int x, int y) => (y * w) + x;

    bool isForeground(int x, int y) {
      final p = resized.getPixel(x, y);
      final luma = (0.2126 * p.r) + (0.7152 * p.g) + (0.0722 * p.b);
      final maxC = [p.r, p.g, p.b].reduce((a, b) => a > b ? a : b).toDouble();
      final minC = [p.r, p.g, p.b].reduce((a, b) => a < b ? a : b).toDouble();
      final saturation = maxC == 0 ? 0 : ((maxC - minC) / maxC) * 255;
      return luma < darkThreshold ||
          (luma < darkThreshold + 10 && saturation > 20);
    }

    final dx = [-1, 0, 1, -1, 1, -1, 0, 1];
    final dy = [-1, -1, -1, 0, 0, 1, 1, 1];

    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final start = index(x, y);
        if (visited[start] || !isForeground(x, y)) {
          visited[start] = true;
          continue;
        }

        final queueX = <int>[x];
        final queueY = <int>[y];
        visited[start] = true;
        int area = 0;
        int minX = x;
        int maxX = x;
        int minY = y;
        int maxY = y;

        for (int q = 0; q < queueX.length; q++) {
          final cx = queueX[q];
          final cy = queueY[q];
          area++;
          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          for (int k = 0; k < dx.length; k++) {
            final nx = cx + dx[k];
            final ny = cy + dy[k];
            if (nx < 0 || ny < 0 || nx >= w || ny >= h) {
              continue;
            }
            final ni = index(nx, ny);
            if (visited[ni]) {
              continue;
            }
            visited[ni] = true;
            if (isForeground(nx, ny)) {
              queueX.add(nx);
              queueY.add(ny);
            }
          }
        }

        if (area > bestArea) {
          bestArea = area;
          bestMinX = minX;
          bestMaxX = maxX;
          bestMinY = minY;
          bestMaxY = maxY;
        }
      }
    }

    final int minValidArea = meanLuma > 140 ? 15 : 40;
    if (bestArea < minValidArea) {
      return {
        'isValid': false,
        'lengthRatio': 1.0,
        'areaRatio': 1.0,
        'centerXNorm': 0.5,
        'centerYNorm': 0.5,
      };
    }

    final bboxW = (bestMaxX - bestMinX + 1).toDouble();
    final bboxH = (bestMaxY - bestMinY + 1).toDouble();
    final longSide = bboxW > bboxH ? bboxW : bboxH;
    final lengthRatio = longSide / (w < h ? w : h);
    final areaRatio = bestArea / totalPixels;
    final centerXNorm = ((bestMinX + bestMaxX) / 2) / w;
    final centerYNorm = ((bestMinY + bestMaxY) / 2) / h;

    return {
      'isValid': true,
      'lengthRatio': lengthRatio,
      'areaRatio': areaRatio,
      'centerXNorm': centerXNorm,
      'centerYNorm': centerYNorm,
    };
  }

  img.Image _enhanceLowLight(img.Image image) {
    final adjusted = img.adjustColor(
      image,
      gamma: 0.82,
      contrast: 1.12,
      brightness: 0.06,
    );

    return img.copyResize(
      adjusted,
      width: image.width,
      height: image.height,
      interpolation: img.Interpolation.linear,
    );
  }

  /// Analyze multiple frames extracted from a video and aggregate results.
  /// [framePaths] is a list of image file paths (frames extracted from video).
  /// Returns the best aggregated result using majority voting + confidence.
  Future<Map<String, dynamic>> detectFishFromFrames(
    List<String> framePaths,
  ) async {
    if (!_isModelLoaded || _interpreter == null) {
      throw Exception('Model not loaded. Call loadModel() first.');
    }

    if (framePaths.isEmpty) {
      throw Exception('No frames provided for analysis.');
    }

    // Vote counters & confidence accumulators per class
    List<int> voteCounts = List.filled(_numClasses, 0);
    List<double> confidenceSums = List.filled(_numClasses, 0.0);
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
        final morphology = _estimateFishMorphology(image);
        final double lengthRatio = morphology['lengthRatio'] as double;
        final bool hasValidMorphology = morphology['isValid'] == true;
        final bool tinyFishProfile =
            hasValidMorphology && lengthRatio <= tinyFishLengthRatioUpperBound;
        final bool closeFishProfile =
            hasValidMorphology && lengthRatio >= closeFishLengthRatioLowerBound;
        final List<double> frameCropScales = closeFishProfile
            ? const [1.0]
            : (tinyFishProfile ? const [1.0, 0.92, 0.85] : const [1.0, 0.95]);

        final result = _classifyImageWithAugmentation(
          image,
          rotationAngles: const [0, 90],
          cropScales: frameCropScales,
          includeCornerCropsForZoom: tinyFishProfile && !closeFishProfile,
          preserveFullBody: closeFishProfile,
        );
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

        print(
          'Frame $i: ${_classLabels[classIdx]} (${(conf * 100).toStringAsFixed(1)}%)',
        );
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
    double maxAvgConf = voteCounts[0] > 0
        ? confidenceSums[0] / voteCounts[0]
        : 0;

    for (int i = 1; i < _numClasses; i++) {
      double avgConf = voteCounts[i] > 0
          ? confidenceSums[i] / voteCounts[i]
          : 0;
      if (voteCounts[i] > maxVotes ||
          (voteCounts[i] == maxVotes && avgConf > maxAvgConf)) {
        winningClass = i;
        maxVotes = voteCounts[i];
        maxAvgConf = avgConf;
      }
    }

    double confidence = maxAvgConf * 100;
    final String detectedLabel = _classLabels[winningClass];
    final double predictedSize = _representativeSizeForLabel(detectedLabel);
    final unknownClassIndex = _classIndex('Unknown');
    final isExplicitUnknownClass =
        (unknownClassIndex >= 0 && winningClass == unknownClassIndex) ||
        _isUnknownLikeLabel(detectedLabel);

    print('--- Video Analysis Summary ---');
    print('Frames analyzed: $totalAnalyzed / ${framePaths.length}');
    for (int i = 0; i < _numClasses; i++) {
      double avg = voteCounts[i] > 0
          ? (confidenceSums[i] / voteCounts[i]) * 100
          : 0;
      print(
        '  ${_classLabels[i]}: ${voteCounts[i]} votes, avg ${avg.toStringAsFixed(1)}%',
      );
    }
    print('Winner: $detectedLabel (${confidence.toStringAsFixed(1)}%)');
    print(
      'Best single frame: #$bestFrameIndex → ${_classLabels[bestFrameClass]} '
      '(${(bestFrameConfidence * 100).toStringAsFixed(1)}%)',
    );

    if (isExplicitUnknownClass || predictedSize <= 0) {
      return {
        'isLowConfidence': true,
        'confidence': double.parse(confidence.toStringAsFixed(1)),
        'detectedClass': detectedLabel,
        'uncertaintyReason': isExplicitUnknownClass
            ? 'explicit_non_tilapia_class_detected'
            : 'unmapped_stage_label',
        'framesAnalyzed': totalAnalyzed,
        'totalFrames': framePaths.length,
        'bestFramePath': framePaths[bestFrameIndex],
      };
    }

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
        for (int i = 0; i < _numClasses; i++)
          _classLabels[i]: {
            'votes': voteCounts[i],
            'avgConfidence': voteCounts[i] > 0
                ? double.parse(
                    ((confidenceSums[i] / voteCounts[i]) * 100).toStringAsFixed(
                      1,
                    ),
                  )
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
