import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/harvest_record.dart';
import 'package:tilapia_manager/models/pond.dart';

class PondDetailData {
  final Pond? pond;
  final List<HarvestRecord> harvestHistory;

  const PondDetailData({required this.pond, required this.harvestHistory});
}

class PondRepository {
  PondRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _ponds(String uid) {
    return _firestore.collection('users').doc(uid).collection('ponds');
  }

  Future<List<Pond>> fetchPonds({required String uid}) async {
    final snapshot = await _ponds(
      uid,
    ).orderBy('createdAt', descending: false).get();
    return snapshot.docs
        .map((doc) => Pond.fromMap(doc.data(), id: doc.id))
        .toList();
  }

  Future<void> addPond({
    required String uid,
    required String name,
    required int fishCount,
    required double pondAreaSqm,
    required String pondType,
    required int stockingMinPerCubicMeter,
    required int stockingMaxPerCubicMeter,
    required DateTime stockedDate,
  }) {
    return _ponds(uid).add({
      'name': name,
      'fishCount': fishCount,
      'pondAreaSqm': pondAreaSqm,
      'pondType': pondType,
      'stockingMinPerCubicMeter': stockingMinPerCubicMeter,
      'stockingMaxPerCubicMeter': stockingMaxPerCubicMeter,
      'stockedDate': Timestamp.fromDate(stockedDate),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deletePond({required String uid, required String pondId}) {
    return _ponds(uid).doc(pondId).delete();
  }

  Future<PondDetailData> fetchPondDetailData({
    required String uid,
    required String pondId,
  }) async {
    final pondDoc = await _ponds(uid).doc(pondId).get();
    final pond = pondDoc.exists
        ? Pond.fromMap(pondDoc.data()!, id: pondDoc.id)
        : null;

    final harvestSnapshot = await _ponds(uid)
        .doc(pondId)
        .collection('harvests')
        .orderBy('harvestDate', descending: true)
        .get();

    final harvestHistory = harvestSnapshot.docs
        .map((doc) => HarvestRecord.fromMap(doc.data(), id: doc.id))
        .toList();

    return PondDetailData(pond: pond, harvestHistory: harvestHistory);
  }

  Future<void> updateFishCount({
    required String uid,
    required String pondId,
    required int fishCount,
  }) {
    return _ponds(uid).doc(pondId).update({'fishCount': fishCount});
  }

  Future<void> updatePondArea({
    required String uid,
    required String pondId,
    required double pondAreaSqm,
  }) {
    return _ponds(uid).doc(pondId).update({'pondAreaSqm': pondAreaSqm});
  }

  Future<void> updatePondDate({
    required String uid,
    required String pondId,
    required String field,
    required DateTime date,
  }) {
    return _ponds(uid).doc(pondId).update({field: Timestamp.fromDate(date)});
  }

  Future<void> addHarvest({
    required String uid,
    required String pondId,
    required HarvestRecord harvest,
  }) {
    return _ponds(uid).doc(pondId).collection('harvests').add({
      ...harvest.toMap(),
      'harvestDate': harvest.harvestDate != null
          ? Timestamp.fromDate(harvest.harvestDate!)
          : null,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteHarvest({
    required String uid,
    required String pondId,
    required String harvestId,
  }) {
    return _ponds(
      uid,
    ).doc(pondId).collection('harvests').doc(harvestId).delete();
  }
}
