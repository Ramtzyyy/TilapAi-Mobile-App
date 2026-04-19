import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/pond_detail_screen.dart';
import 'package:tilapia_manager/services/pond_repository.dart';

void main() {
  group('PondDetailScreen', () {
    testWidgets('adds harvest record and decreases fish count', (tester) async {
      final firestore = FakeFirebaseFirestore();
      const uid = 'test-user';
      const pondId = 'pond-1';

      await firestore.collection('users').doc(uid).collection('ponds').doc(pondId).set({
        'name': 'Demo Pond',
        'fishCount': 50,
        'stockedDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: PondDetailScreen(
            pondId: pondId,
            testUserId: uid,
            pondRepository: PondRepository(firestore: firestore),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Record Harvest').first);
      await tester.tap(find.text('Record Harvest').first);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Fish Harvested'), '10');
      await tester.enterText(find.widgetWithText(TextField, 'Average Weight (kg)'), '0.5');
      await tester.enterText(find.widgetWithText(TextField, 'Notes (optional)'), 'batch add');

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save Harvest'));
      await tester.pumpAndSettle();

      expect(find.text('Harvest recorded successfully!'), findsOneWidget);
      expect(find.text('10 fish'), findsOneWidget);

      final harvests = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .collection('harvests')
          .get();
      expect(harvests.docs.length, 1);

      final harvestData = harvests.docs.first.data();
      expect(harvestData['fishHarvested'], 10);
      expect(harvestData['averageWeight'], 0.5);
      expect(harvestData['totalWeight'], 5.0);
      expect(harvestData['notes'], 'batch add');

      final pondDoc = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .get();
      expect(pondDoc.data()?['fishCount'], 40);
    });

    testWidgets('deletes harvest record and restores fish count', (tester) async {
      final firestore = FakeFirebaseFirestore();
      const uid = 'test-user';
      const pondId = 'pond-1';

      await firestore.collection('users').doc(uid).collection('ponds').doc(pondId).set({
        'name': 'Demo Pond',
        'fishCount': 40,
        'stockedDate': Timestamp.fromDate(DateTime(2026, 1, 1)),
      });

      await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .collection('harvests')
          .doc('harvest-1')
          .set({
        'fishHarvested': 7,
        'averageWeight': 0.5,
        'totalWeight': 3.5,
        'harvestDate': Timestamp.fromDate(DateTime(2026, 4, 1)),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: PondDetailScreen(
            pondId: pondId,
            testUserId: uid,
            pondRepository: PondRepository(firestore: firestore),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Demo Pond'), findsOneWidget);
      await tester.ensureVisible(find.text('7 fish'));
      expect(find.text('7 fish'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Delete harvest'));
      await tester.tap(find.byTooltip('Delete harvest'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Harvest record deleted'), findsOneWidget);
      expect(find.text('No harvest recorded yet'), findsOneWidget);

      final harvests = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .collection('harvests')
          .get();
      expect(harvests.docs, isEmpty);

      final pondDoc = await firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .get();
      expect(pondDoc.data()?['fishCount'], 47);
    });
  });
}
