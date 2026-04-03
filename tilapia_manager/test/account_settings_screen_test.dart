import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/account_settings_screen.dart';
import 'package:tilapia_manager/services/pond_repository.dart';
import 'package:tilapia_manager/services/user_profile_repository.dart';

void main() {
  group('AccountSettingsScreen', () {
    testWidgets('loads profile and saves updates using repositories',
        (tester) async {
      final firestore = FakeFirebaseFirestore();
      const uid = 'test-user';

      await firestore.collection('users').doc(uid).set({
        'farmName': 'Old Farm',
        'location': 'Old Location',
      });

      await firestore.collection('users').doc(uid).collection('ponds').doc('p1').set({
        'name': 'Pond One',
        'fishCount': 12,
        'createdAt': DateTime(2026, 4, 1).toIso8601String(),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: AccountSettingsScreen(
            testUserId: uid,
            pondRepository: PondRepository(firestore: firestore),
            userProfileRepository: UserProfileRepository(firestore: firestore),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Old Farm'), findsOneWidget);
      expect(find.text('Old Location'), findsOneWidget);
      expect(find.text('Pond One'), findsOneWidget);

      final farmField = find.byType(TextFormField).at(0);
      final locationField = find.byType(TextFormField).at(1);

      await tester.enterText(farmField, 'New Farm');
      await tester.enterText(locationField, 'New Location');

      await tester.tap(find.text('Save Farm Profile'));
      await tester.pumpAndSettle();

      expect(find.textContaining('saved successfully'), findsOneWidget);

      final updated = await firestore.collection('users').doc(uid).get();
      final data = updated.data()!;
      expect(data['farmName'], 'New Farm');
      expect(data['location'], 'New Location');
      expect(data['updatedAt'], isA<String>());
    });
  });
}
