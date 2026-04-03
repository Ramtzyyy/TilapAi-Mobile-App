import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/services/scan_repository.dart';

void main() {
  group('ScanRepository', () {
    late FakeFirebaseFirestore firestore;
    late ScanRepository repository;
    const uid = 'user-1';

    setUp(() {
      firestore = FakeFirebaseFirestore();
      repository = ScanRepository(firestore: firestore);
    });

    test('saveScanAndLatest writes scan and latestScan summary', () async {
      await firestore.collection('users').doc(uid).collection('ponds').doc('p1').set({
        'name': 'Pond One',
      });

      const scan = ScanRecord(
        size: 12,
        representativeSizeCm: 12,
        sizeRangeCm: '10-20 cm',
        weightRangeG: '80-250 g',
        sizeMode: 'stage_representative_range',
        confidence: 88,
        stage: 'Grower',
        stageNumber: 4,
        feedType: 'Grower pellets',
        feedAmount: '3-5% body weight',
        feedFrequency: '2-3 times daily',
        nextStage: 'Finisher',
        daysToNextStage: 30,
        imageUrl: '/tmp/scan.jpg',
        pondName: 'Pond One',
        scanType: 'image',
        framesAnalyzed: 1,
      );

      final scanId = await repository.saveScanAndLatest(
        uid: uid,
        pondId: 'p1',
        scanRecord: scan,
      );

      expect(scanId, isNotEmpty);

      final scans = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .collection('scans')
          .get();
      expect(scans.docs.length, 1);

      final savedScan = scans.docs.single.data();
      expect(savedScan['stage'], 'Grower');
      expect(savedScan['feedType'], 'Grower pellets');
      expect(savedScan['scanType'], 'image');

      final pondDoc = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .get();
      final latest = Map<String, dynamic>.from(
        (pondDoc.data()!['latestScan'] as Map),
      );

      expect(latest['scanId'], scanId);
      expect(latest['stage'], 'Grower');
      expect(latest['stageNumber'], 4);
      expect(latest['scanType'], 'image');
    });

    test('saveScanAndLatestWithSummary uses explicit latest summary', () async {
      await firestore.collection('users').doc(uid).collection('ponds').doc('p2').set({
        'name': 'Pond Two',
      });

      const scan = ScanRecord(
        size: 6,
        representativeSizeCm: 6,
        confidence: 72,
        stage: 'Starter',
        stageNumber: 3,
        feedType: 'Small pellets',
        scanType: 'video',
        framesAnalyzed: 4,
      );

      const summary = LatestScanSummary(
        size: 6,
        representativeSizeCm: 6,
        confidence: 72,
        stage: 'Custom Stage',
        stageNumber: 99,
        feedType: 'Custom Feed',
        scanType: 'video',
        framesAnalyzed: 4,
      );

      final scanId = await repository.saveScanAndLatestWithSummary(
        uid: uid,
        pondId: 'p2',
        scanRecord: scan,
        latestSummary: summary,
      );

      final pondDoc = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p2')
          .get();
      final latest = Map<String, dynamic>.from(
        (pondDoc.data()!['latestScan'] as Map),
      );

      expect(latest['scanId'], scanId);
      expect(latest['stage'], 'Custom Stage');
      expect(latest['stageNumber'], 99);
      expect(latest['feedType'], 'Custom Feed');
      expect(latest['scanType'], 'video');
    });

    test('backfillLatestScanSummaries populates only missing latestScan', () async {
      await firestore.collection('users').doc(uid).collection('ponds').doc('p3').set({
        'name': 'Needs Backfill',
      });
      await firestore.collection('users').doc(uid).collection('ponds').doc('p4').set({
        'name': 'Has Latest',
        'latestScan': {
          'scanId': 'keep-me',
          'stage': 'Starter',
          'stageNumber': 3,
          'size': 7.0,
          'representativeSizeCm': 7.0,
          'confidence': 77.0,
          'feedType': 'Small pellets',
        },
      });

      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p3')
          .collection('scans')
          .doc('older')
          .set({
        'size': 5.0,
        'confidence': 60.0,
        'stage': 'Starter',
        'stageNumber': 3,
        'feedType': 'Small pellets',
        'scannedAt': Timestamp.fromDate(DateTime(2026, 3, 1)),
      });

      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p3')
          .collection('scans')
          .doc('newer')
          .set({
        'size': 12.0,
        'confidence': 91.0,
        'stage': 'Grower',
        'stageNumber': 4,
        'feedType': 'Grower pellets',
        'scannedAt': Timestamp.fromDate(DateTime(2026, 4, 1)),
      });

      await repository.backfillLatestScanSummaries(uid);

      final p3 = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p3')
          .get();
      final p3Latest = Map<String, dynamic>.from((p3.data()!['latestScan'] as Map));
      expect(p3Latest['scanId'], 'newer');
      expect(p3Latest['stage'], 'Grower');
      expect(p3Latest['stageNumber'], 4);

      final p4 = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p4')
          .get();
      final p4Latest = Map<String, dynamic>.from((p4.data()!['latestScan'] as Map));
      expect(p4Latest['scanId'], 'keep-me');
      expect(p4Latest['stage'], 'Starter');
    });
  });
}