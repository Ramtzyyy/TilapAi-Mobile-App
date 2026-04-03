import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';

void main() {
  group('LatestScanSummary', () {
    test('fromMap parses firestore-like payload', () {
      final scannedAt = DateTime(2026, 4, 1, 9, 0);

      final summary = LatestScanSummary.fromMap({
        'scanId': 'scan-1',
        'size': 15,
        'representativeSizeCm': 15.0,
        'sizeRangeCm': '10-20 cm',
        'weightRangeG': '80-250 g',
        'sizeMode': 'stage_representative_range',
        'confidence': 87.5,
        'stage': 'Grower',
        'stageNumber': 4,
        'feedType': 'Grower pellets',
        'scanType': 'image',
        'framesAnalyzed': 1,
        'imageUrl': '/tmp/fish.jpg',
        'scannedAt': Timestamp.fromDate(scannedAt),
      });

      expect(summary.scanId, 'scan-1');
      expect(summary.size, 15.0);
      expect(summary.representativeSizeCm, 15.0);
      expect(summary.sizeRangeCm, '10-20 cm');
      expect(summary.weightRangeG, '80-250 g');
      expect(summary.sizeMode, 'stage_representative_range');
      expect(summary.confidence, 87.5);
      expect(summary.stage, 'Grower');
      expect(summary.stageNumber, 4);
      expect(summary.feedType, 'Grower pellets');
      expect(summary.scanType, 'image');
      expect(summary.framesAnalyzed, 1);
      expect(summary.imageUrl, '/tmp/fish.jpg');
      expect(summary.scannedAt, scannedAt);
    });

    test('fromMap coerces string numbers and applies defaults', () {
      final summary = LatestScanSummary.fromMap({
        'size': '7.5',
        'confidence': '63.1',
        'stageNumber': '3',
        'stage': null,
        'feedType': null,
      });

      expect(summary.size, 7.5);
      expect(summary.representativeSizeCm, 7.5);
      expect(summary.confidence, 63.1);
      expect(summary.stageNumber, 3);
      expect(summary.stage, 'Unknown');
      expect(summary.feedType, 'Unknown');
    });

    test('toMap omits null fields', () {
      const summary = LatestScanSummary(
        size: 5,
        representativeSizeCm: 5,
        confidence: 70,
        stage: 'Starter',
        stageNumber: 3,
        feedType: 'Small pellets',
      );

      final map = summary.toMap();

      expect(map['size'], 5.0);
      expect(map['representativeSizeCm'], 5.0);
      expect(map['confidence'], 70.0);
      expect(map['stage'], 'Starter');
      expect(map.containsKey('scanId'), isFalse);
      expect(map.containsKey('scannedAt'), isFalse);
      expect(map.containsKey('imageUrl'), isFalse);
    });

    test('round-trip keeps key values', () {
      final original = LatestScanSummary(
        scanId: 'scan-9',
        size: 10,
        representativeSizeCm: 10,
        sizeRangeCm: '5-10 cm',
        weightRangeG: '20-80 g',
        sizeMode: 'stage_representative_range',
        confidence: 91.2,
        stage: 'Starter',
        stageNumber: 3,
        feedType: 'Small pellets',
        scanType: 'video',
        framesAnalyzed: 6,
        imageUrl: '/tmp/thumb.jpg',
        scannedAt: DateTime(2026, 4, 1, 11, 15),
      );

      final parsed = LatestScanSummary.fromMap(original.toMap());

      expect(parsed.scanId, original.scanId);
      expect(parsed.size, original.size);
      expect(parsed.representativeSizeCm, original.representativeSizeCm);
      expect(parsed.stage, original.stage);
      expect(parsed.stageNumber, original.stageNumber);
      expect(parsed.feedType, original.feedType);
      expect(parsed.scanType, original.scanType);
      expect(parsed.framesAnalyzed, original.framesAnalyzed);
      expect(parsed.imageUrl, original.imageUrl);
      expect(parsed.scannedAt, original.scannedAt);
    });
  });
}
