import 'package:cloud_firestore/cloud_firestore.dart';

class HarvestRecord {
  final String? id;
  final int fishHarvested;
  final double averageWeight;
  final double totalWeight;
  final DateTime? harvestDate;
  final String notes;
  final DateTime? createdAt;

  const HarvestRecord({
    this.id,
    required this.fishHarvested,
    required this.averageWeight,
    required this.totalWeight,
    this.harvestDate,
    this.notes = '',
    this.createdAt,
  });

  factory HarvestRecord.fromMap(Map<String, dynamic> map, {String? id}) {
    return HarvestRecord(
      id: id,
      fishHarvested: _asInt(map['fishHarvested']) ?? 0,
      averageWeight: _asDouble(map['averageWeight']) ?? 0,
      totalWeight: _asDouble(map['totalWeight']) ?? 0,
      harvestDate: _asDateTime(map['harvestDate']),
      notes: (map['notes'] as String?) ?? '',
      createdAt: _asDateTime(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'fishHarvested': fishHarvested,
      'averageWeight': averageWeight,
      'totalWeight': totalWeight,
      'harvestDate': harvestDate,
      'notes': notes,
      'createdAt': createdAt,
    };

    map.removeWhere((key, value) => value == null);
    return map;
  }

  static int? _asInt(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  static double? _asDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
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