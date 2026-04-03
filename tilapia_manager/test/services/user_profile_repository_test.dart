import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/user_farm_profile.dart';
import 'package:tilapia_manager/services/user_profile_repository.dart';

void main() {
  group('UserProfileRepository', () {
    late FakeFirebaseFirestore firestore;
    late UserProfileRepository repository;
    const uid = 'user-1';

    setUp(() {
      firestore = FakeFirebaseFirestore();
      repository = UserProfileRepository(firestore: firestore);
    });

    test('fetchFarmProfile returns null when profile does not exist', () async {
      final profile = await repository.fetchFarmProfile(uid: uid);
      expect(profile, isNull);
    });

    test('saveFarmProfile persists data and fetchFarmProfile reads it', () async {
      await repository.saveFarmProfile(
        uid: uid,
        profile: UserFarmProfile(
          farmName: 'Blue Wave',
          location: 'Laguna',
          updatedAt: DateTime(2026, 4, 1, 10, 0),
        ),
      );

      final profile = await repository.fetchFarmProfile(uid: uid);

      expect(profile, isNotNull);
      expect(profile!.farmName, 'Blue Wave');
      expect(profile.location, 'Laguna');
      expect(profile.updatedAt, isNotNull);

      final raw = await firestore.collection('users').doc(uid).get();
      final rawData = raw.data()!;
      expect(rawData['updatedAt'], isA<String>());
    });
  });
}
