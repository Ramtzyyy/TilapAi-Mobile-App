import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';

class ScanRecord {
  final double size;
  final double representativeSizeCm;
  final String? sizeRangeCm;
  final String? weightRangeG;
  final String? sizeMode;
  final double confidence;
  final String stage;
  final int stageNumber;
  final String feedType;
  final String? feedAmount;
  final String? feedFrequency;
  final String? nextStage;
  final int? daysToNextStage;
  final String? imageUrl;
  final String? pondName;
  final String? scanType;
  final String? samplingSessionId;
  final int? framesAnalyzed;
  final DateTime? scannedAt;

  const ScanRecord({
    required this.size,
    required this.representativeSizeCm,
    this.sizeRangeCm,
    this.weightRangeG,
    this.sizeMode,
    required this.confidence,
    required this.stage,
    required this.stageNumber,
    required this.feedType,
    this.feedAmount,
    this.feedFrequency,
    this.nextStage,
    this.daysToNextStage,
    this.imageUrl,
    this.pondName,
    this.scanType,
    this.samplingSessionId,
    this.framesAnalyzed,
    this.scannedAt,
  });

  factory ScanRecord.fromMap(Map<String, dynamic> map) {
    return ScanRecord(
      size: _asDouble(map['size']) ?? 0,
      representativeSizeCm:
          _asDouble(map['representativeSizeCm']) ??
          (_asDouble(map['size']) ?? 0),
      sizeRangeCm: map['sizeRangeCm'] as String?,
      weightRangeG: map['weightRangeG'] as String?,
      sizeMode: map['sizeMode'] as String?,
      confidence: _asDouble(map['confidence']) ?? 0,
      stage: (map['stage'] as String?) ?? 'Unknown',
      stageNumber: _asInt(map['stageNumber']) ?? 0,
      feedType: (map['feedType'] as String?) ?? 'Unknown',
      feedAmount: map['feedAmount'] as String?,
      feedFrequency: map['feedFrequency'] as String?,
      nextStage: map['nextStage'] as String?,
      daysToNextStage: _asInt(map['daysToNextStage']),
      imageUrl: map['imageUrl'] as String?,
      pondName: map['pondName'] as String?,
      scanType: map['scanType'] as String?,
      samplingSessionId: map['samplingSessionId'] as String?,
      framesAnalyzed: _asInt(map['framesAnalyzed']),
      scannedAt: _asDateTime(map['scannedAt']),
    );
  }

  factory ScanRecord.fromAnalysisMap(
    Map<String, dynamic> analysis, {
    required String scanType,
    String? imageUrl,
    String? pondName,
    int? framesAnalyzed,
    String? samplingSessionId,
  }) {
    return ScanRecord(
      size: _asDouble(analysis['size']) ?? 0,
      representativeSizeCm:
          _asDouble(analysis['representativeSizeCm']) ??
          (_asDouble(analysis['size']) ?? 0),
      sizeRangeCm: analysis['sizeRangeCm'] as String?,
      weightRangeG: analysis['weightRangeG'] as String?,
      sizeMode: analysis['sizeMode'] as String?,
      confidence: _asDouble(analysis['confidence']) ?? 0,
      stage: (analysis['stage'] as String?) ?? 'Unknown',
      stageNumber: _asInt(analysis['stageNumber']) ?? 0,
      feedType: (analysis['feedType'] as String?) ?? 'Unknown',
      feedAmount: analysis['feedAmount'] as String?,
      feedFrequency: analysis['feedFrequency'] as String?,
      nextStage: analysis['nextStage'] as String?,
      daysToNextStage: _asInt(analysis['daysToNextStage']),
      imageUrl: imageUrl,
      pondName: pondName,
      scanType: scanType,
      samplingSessionId: samplingSessionId,
      framesAnalyzed: framesAnalyzed ?? _asInt(analysis['framesAnalyzed']),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'size': size,
      'representativeSizeCm': representativeSizeCm,
      'sizeRangeCm': sizeRangeCm,
      'weightRangeG': weightRangeG,
      'sizeMode': sizeMode,
      'confidence': confidence,
      'stage': stage,
      'stageNumber': stageNumber,
      'feedType': feedType,
      'feedAmount': feedAmount,
      'feedFrequency': feedFrequency,
      'nextStage': nextStage,
      'daysToNextStage': daysToNextStage,
      'imageUrl': imageUrl,
      'pondName': pondName,
      'scanType': scanType,
      'samplingSessionId': samplingSessionId,
      'framesAnalyzed': framesAnalyzed,
      'scannedAt': scannedAt,
    };

    map.removeWhere((key, value) => value == null);
    return map;
  }

  LatestScanSummary toLatestScanSummary({String? scanId, DateTime? scannedAt}) {
    return LatestScanSummary(
      scanId: scanId,
      size: size,
      representativeSizeCm: representativeSizeCm,
      sizeRangeCm: sizeRangeCm,
      weightRangeG: weightRangeG,
      sizeMode: sizeMode,
      confidence: confidence,
      stage: stage,
      stageNumber: stageNumber,
      feedType: feedType,
      scanType: scanType,
      framesAnalyzed: framesAnalyzed,
      imageUrl: imageUrl,
      scannedAt: scannedAt ?? this.scannedAt,
    );
  }

  static double? _asDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  static int? _asInt(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  static DateTime? _asDateTime(dynamic value) {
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
}
