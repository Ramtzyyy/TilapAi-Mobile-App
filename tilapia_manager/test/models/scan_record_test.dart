import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/scan_record.dart';

void main() {
  group('ScanRecord', () {
    test('fromMap parses firestore-like payload', () {
      final scannedAt = DateTime(2026, 4, 1, 14, 0);

      final record = ScanRecord.fromMap({
        'size': 15,
        'representativeSizeCm': 15.0,
        'sizeRangeCm': '10-20 cm',
        'weightRangeG': '80-250 g',
        'sizeMode': 'stage_representative_range',
        'confidence': 88.4,
        'stage': 'Grower',
        'stageNumber': 4,
        'feedType': 'Grower pellets',
        'feedAmount': '3-5% body weight',
        'feedFrequency': '2-3 times daily',
        'nextStage': 'Finisher',
        'daysToNextStage': 35,
        'imageUrl': '/tmp/scan.jpg',
        'pondName': 'Pond A',
        'scanType': 'image',
        'framesAnalyzed': 1,
        'scannedAt': Timestamp.fromDate(scannedAt),
      });

      expect(record.size, 15.0);
      expect(record.representativeSizeCm, 15.0);
      expect(record.sizeRangeCm, '10-20 cm');
      expect(record.weightRangeG, '80-250 g');
      expect(record.sizeMode, 'stage_representative_range');
      expect(record.confidence, 88.4);
      expect(record.stage, 'Grower');
      expect(record.stageNumber, 4);
      expect(record.feedType, 'Grower pellets');
      expect(record.feedAmount, '3-5% body weight');
      expect(record.feedFrequency, '2-3 times daily');
      expect(record.nextStage, 'Finisher');
      expect(record.daysToNextStage, 35);
      expect(record.imageUrl, '/tmp/scan.jpg');
      expect(record.pondName, 'Pond A');
      expect(record.scanType, 'image');
      expect(record.framesAnalyzed, 1);
      expect(record.scannedAt, scannedAt);
    });

    test('fromAnalysisMap uses overrides and falls back safely', () {
      final record = ScanRecord.fromAnalysisMap(
        {
          'size': '7.5',
          'confidence': '61.2',
          'stageNumber': '3',
          'stage': 'Starter',
          'feedType': 'Small pellets',
          'framesAnalyzed': 4,
        },
        scanType: 'video',
        imageUrl: '/tmp/thumb.jpg',
        pondName: 'Pond B',
      );

      expect(record.size, 7.5);
      expect(record.representativeSizeCm, 7.5);
      expect(record.confidence, 61.2);
      expect(record.stage, 'Starter');
      expect(record.stageNumber, 3);
      expect(record.feedType, 'Small pellets');
      expect(record.scanType, 'video');
      expect(record.imageUrl, '/tmp/thumb.jpg');
      expect(record.pondName, 'Pond B');
      expect(record.framesAnalyzed, 4);
    });

    test('toLatestScanSummary maps key fields and override scannedAt', () {
      final sourceTime = DateTime(2026, 4, 1, 8, 30);
      final overrideTime = DateTime(2026, 4, 1, 9, 45);

      final record = ScanRecord(
        size: 12,
        representativeSizeCm: 12,
        sizeRangeCm: '10-20 cm',
        weightRangeG: '80-250 g',
        sizeMode: 'stage_representative_range',
        confidence: 90.0,
        stage: 'Grower',
        stageNumber: 4,
        feedType: 'Grower pellets',
        imageUrl: '/tmp/scan.jpg',
        scanType: 'image',
        framesAnalyzed: 1,
        scannedAt: sourceTime,
      );

      final summary = record.toLatestScanSummary(
        scanId: 'scan-22',
        scannedAt: overrideTime,
      );

      expect(summary.scanId, 'scan-22');
      expect(summary.size, 12.0);
      expect(summary.representativeSizeCm, 12.0);
      expect(summary.stage, 'Grower');
      expect(summary.stageNumber, 4);
      expect(summary.feedType, 'Grower pellets');
      expect(summary.imageUrl, '/tmp/scan.jpg');
      expect(summary.scanType, 'image');
      expect(summary.framesAnalyzed, 1);
      expect(summary.scannedAt, overrideTime);
    });

    test('round-trip keeps core values', () {
      final original = ScanRecord(
        size: 9,
        representativeSizeCm: 9,
        confidence: 79.5,
        stage: 'Starter',
        stageNumber: 3,
        feedType: 'Small pellets',
        feedAmount: '5-7% body weight',
        nextStage: 'Grower',
        daysToNextStage: 28,
        imageUrl: '/tmp/scan2.jpg',
        pondName: 'Pond C',
        scanType: 'image',
        scannedAt: DateTime(2026, 4, 1, 12, 0),
      );

      final parsed = ScanRecord.fromMap(original.toMap());

      expect(parsed.size, original.size);
      expect(parsed.representativeSizeCm, original.representativeSizeCm);
      expect(parsed.confidence, original.confidence);
      expect(parsed.stage, original.stage);
      expect(parsed.stageNumber, original.stageNumber);
      expect(parsed.feedType, original.feedType);
      expect(parsed.feedAmount, original.feedAmount);
      expect(parsed.nextStage, original.nextStage);
      expect(parsed.daysToNextStage, original.daysToNextStage);
      expect(parsed.imageUrl, original.imageUrl);
      expect(parsed.pondName, original.pondName);
      expect(parsed.scanType, original.scanType);
      expect(parsed.scannedAt, original.scannedAt);
    });
  });
}
