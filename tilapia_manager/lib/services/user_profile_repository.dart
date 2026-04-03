import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/user_farm_profile.dart';

class UserProfileRepository {
  UserProfileRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) {
    return _firestore.collection('users').doc(uid);
  }

  Future<UserFarmProfile?> fetchFarmProfile({required String uid}) async {
    final doc = await _userDoc(uid).get();
    if (!doc.exists) {
      return null;
    }
    final data = doc.data();
    if (data == null) {
      return null;
    }
    return UserFarmProfile.fromMap(data);
  }

  Future<void> saveFarmProfile({
    required String uid,
    required UserFarmProfile profile,
  }) {
    return _userDoc(uid).set(profile.toMap(), SetOptions(merge: true));
  }
}