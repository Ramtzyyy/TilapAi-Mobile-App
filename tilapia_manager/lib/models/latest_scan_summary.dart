import 'package:cloud_firestore/cloud_firestore.dart';

class LatestScanSummary {
  final String? scanId;
  final double size;
  final double representativeSizeCm;
  final String? sizeRangeCm;
  final String? weightRangeG;
  final String? sizeMode;
  final double confidence;
  final String stage;
  final int stageNumber;
  final String feedType;
  final String? scanType;
  final int? framesAnalyzed;
  final String? imageUrl;
  final DateTime? scannedAt;

  const LatestScanSummary({
    this.scanId,
    required this.size,
    required this.representativeSizeCm,
    this.sizeRangeCm,
    this.weightRangeG,
    this.sizeMode,
    required this.confidence,
    required this.stage,
    required this.stageNumber,
    required this.feedType,
    this.scanType,
    this.framesAnalyzed,
    this.imageUrl,
    this.scannedAt,
  });

  factory LatestScanSummary.fromMap(Map<String, dynamic> map) {
    return LatestScanSummary(
      scanId: map['scanId'] as String?,
      size: _asDouble(map['size']) ?? 0,
      representativeSizeCm:
          _asDouble(map['representativeSizeCm']) ?? (_asDouble(map['size']) ?? 0),
      sizeRangeCm: map['sizeRangeCm'] as String?,
      weightRangeG: map['weightRangeG'] as String?,
      sizeMode: map['sizeMode'] as String?,
      confidence: _asDouble(map['confidence']) ?? 0,
      stage: (map['stage'] as String?) ?? 'Unknown',
      stageNumber: _asInt(map['stageNumber']) ?? 0,
      feedType: (map['feedType'] as String?) ?? 'Unknown',
      scanType: map['scanType'] as String?,
      framesAnalyzed: _asInt(map['framesAnalyzed']),
      imageUrl: map['imageUrl'] as String?,
      scannedAt: _asDateTime(map['scannedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'scanId': scanId,
      'size': size,
      'representativeSizeCm': representativeSizeCm,
      'sizeRangeCm': sizeRangeCm,
      'weightRangeG': weightRangeG,
      'sizeMode': sizeMode,
      'confidence': confidence,
      'stage': stage,
      'stageNumber': stageNumber,
      'feedType': feedType,
      'scanType': scanType,
      'framesAnalyzed': framesAnalyzed,
      'imageUrl': imageUrl,
      'scannedAt': scannedAt,
    };

    map.removeWhere((key, value) => value == null);
    return map;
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
