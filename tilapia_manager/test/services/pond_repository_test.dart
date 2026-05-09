import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/harvest_record.dart';
import 'package:tilapia_manager/services/pond_repository.dart';

void main() {
  group('PondRepository', () {
    late FakeFirebaseFirestore firestore;
    late PondRepository repository;
    const uid = 'user-1';

    setUp(() {
      firestore = FakeFirebaseFirestore();
      repository = PondRepository(firestore: firestore);
    });

    test('fetchPonds returns typed ponds ordered by createdAt asc', () async {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('b')
          .set({
            'name': 'Pond B',
            'fishCount': 20,
            'createdAt': Timestamp.fromDate(DateTime(2026, 4, 2)),
          });
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('a')
          .set({
            'name': 'Pond A',
            'fishCount': 10,
            'createdAt': Timestamp.fromDate(DateTime(2026, 4, 1)),
          });

      final ponds = await repository.fetchPonds(uid: uid);

      expect(ponds.length, 2);
      expect(ponds.first.id, 'a');
      expect(ponds.first.name, 'Pond A');
      expect(ponds.last.id, 'b');
    });

    test('addPond stores record in user ponds collection', () async {
      await repository.addPond(
        uid: uid,
        name: 'New Pond',
        fishCount: 33,
        pondAreaSqm: 50,
        pondType: 'Standard',
        stockingMinPerCubicMeter: 5,
        stockingMaxPerCubicMeter: 6,
        stockedDate: DateTime(2026, 4, 1),
      );

      final snapshot = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .where('name', isEqualTo: 'New Pond')
          .get();

      expect(snapshot.docs.length, 1);
      final data = snapshot.docs.first.data();
      expect(data['fishCount'], 33);
      expect(data['pondType'], 'Standard');
      expect(data['stockingMinPerCubicMeter'], 5);
      expect(data['stockingMaxPerCubicMeter'], 6);
      expect(data['stockedDate'], isA<Timestamp>());
      expect(data.containsKey('createdAt'), isTrue);
    });

    test('updateFishCount and updatePondDate update pond fields', () async {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .set({'name': 'Pond One', 'fishCount': 12});

      await repository.updateFishCount(uid: uid, pondId: 'p1', fishCount: 99);
      await repository.updatePondDate(
        uid: uid,
        pondId: 'p1',
        field: 'harvestDate',
        date: DateTime(2026, 9, 1),
      );

      final updated = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .get();

      final data = updated.data()!;
      expect(data['fishCount'], 99);
      expect(data['harvestDate'], isA<Timestamp>());
    });

    test('fetchPondDetailData returns pond and harvest history', () async {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .set({'name': 'Pond One', 'fishCount': 42});

      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .collection('harvests')
          .doc('h1')
          .set({
            'fishHarvested': 5,
            'averageWeight': 0.4,
            'totalWeight': 2.0,
            'harvestDate': Timestamp.fromDate(DateTime(2026, 4, 1)),
          });

      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .collection('harvests')
          .doc('h2')
          .set({
            'fishHarvested': 8,
            'averageWeight': 0.5,
            'totalWeight': 4.0,
            'harvestDate': Timestamp.fromDate(DateTime(2026, 4, 3)),
          });

      final detail = await repository.fetchPondDetailData(
        uid: uid,
        pondId: 'p1',
      );

      expect(detail.pond, isNotNull);
      expect(detail.pond!.name, 'Pond One');
      expect(detail.harvestHistory.length, 2);
      // Descending by harvestDate
      expect(detail.harvestHistory.first.id, 'h2');
      expect(detail.harvestHistory.last.id, 'h1');
    });

    test('addHarvest and deleteHarvest mutate harvest subcollection', () async {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .set({'name': 'Pond One'});

      await repository.addHarvest(
        uid: uid,
        pondId: 'p1',
        harvest: const HarvestRecord(
          fishHarvested: 3,
          averageWeight: 0.6,
          totalWeight: 1.8,
          harvestDate: null,
          notes: 'test',
        ),
      );

      final afterAdd = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .collection('harvests')
          .get();
      expect(afterAdd.docs.length, 1);

      final harvestId = afterAdd.docs.first.id;
      await repository.deleteHarvest(
        uid: uid,
        pondId: 'p1',
        harvestId: harvestId,
      );

      final afterDelete = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .collection('harvests')
          .get();
      expect(afterDelete.docs, isEmpty);
    });

    test('deletePond removes pond document', () async {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .set({'name': 'Pond One'});

      await repository.deletePond(uid: uid, pondId: 'p1');

      final doc = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc('p1')
          .get();
      expect(doc.exists, isFalse);
    });
  });
}
