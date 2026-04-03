import 'package:cloud_firestore/cloud_firestore.dart';

class UserFarmProfile {
  final String farmName;
  final String location;
  final DateTime? updatedAt;

  const UserFarmProfile({
    required this.farmName,
    required this.location,
    this.updatedAt,
  });

  factory UserFarmProfile.fromMap(Map<String, dynamic> map) {
    return UserFarmProfile(
      farmName: (map['farmName'] as String?) ?? '',
      location: (map['location'] as String?) ?? '',
      updatedAt: _asDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'farmName': farmName,
      'location': location,
      // Keep string format for backward compatibility with existing docs.
      'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
    };

    map.removeWhere((key, value) => value == null);
    return map;
  }

  static DateTime? _asDateTime(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }
    if (value is DateTime) {
      return value;
    }
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}