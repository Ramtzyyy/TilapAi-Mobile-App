import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/services/network_resilience.dart';

class ScanRepository {
  ScanRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _pondsRef(String uid) {
    return _firestore.collection('users').doc(uid).collection('ponds');
  }

  Future<String> saveScanAndLatest({
    required String uid,
    required String pondId,
    required ScanRecord scanRecord,
  }) {
    return saveScanAndLatestWithSummary(
      uid: uid,
      pondId: pondId,
      scanRecord: scanRecord,
      latestSummary: scanRecord.toLatestScanSummary(),
    );
  }

  Future<String> saveScanOnly({
    required String uid,
    required String pondId,
    required ScanRecord scanRecord,
  }) async {
    final pondRef = _pondsRef(uid).doc(pondId);
    final scanRef = await runWithRetry(
      () => pondRef.collection('scans').add({
        ...scanRecord.toMap(),
        'scannedAt': FieldValue.serverTimestamp(),
      }),
    );

    return scanRef.id;
  }

  Future<String> saveScanAndLatestWithSummary({
    required String uid,
    required String pondId,
    required ScanRecord scanRecord,
    required LatestScanSummary latestSummary,
  }) async {
    final pondRef = _pondsRef(uid).doc(pondId);

    final scanRef = await runWithRetry(
      () => pondRef.collection('scans').add({
        ...scanRecord.toMap(),
        'scannedAt': FieldValue.serverTimestamp(),
      }),
    );

    final latestPayload = {
      ...latestSummary.toMap(),
      'scanId': scanRef.id,
      'scannedAt': FieldValue.serverTimestamp(),
    };

    await runWithRetry(
      () => pondRef.set(
        {'latestScan': latestPayload},
        SetOptions(merge: true),
      ),
    );

    return scanRef.id;
  }

  Future<void> backfillLatestScanSummaries(String uid) async {
    final pondsSnapshot = await _pondsRef(uid).get();

    for (final pondDoc in pondsSnapshot.docs) {
      final pondData = pondDoc.data();
      if (pondData['latestScan'] != null) {
        continue;
      }

      final latestScanSnapshot = await _pondsRef(uid)
          .doc(pondDoc.id)
          .collection('scans')
          .orderBy('scannedAt', descending: true)
          .limit(1)
          .get();

      if (latestScanSnapshot.docs.isEmpty) {
        continue;
      }

      final latestScanDoc = latestScanSnapshot.docs.first;
      final latestScanRecord = ScanRecord.fromMap(latestScanDoc.data());
      final latestSummary = latestScanRecord.toLatestScanSummary(
        scanId: latestScanDoc.id,
      );

      await _pondsRef(uid).doc(pondDoc.id).set(
        {'latestScan': latestSummary.toMap()},
        SetOptions(merge: true),
      );
    }
  }
}