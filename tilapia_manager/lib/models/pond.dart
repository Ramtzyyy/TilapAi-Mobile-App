import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';

class Pond {
  final String? id;
  final String name;
  final int fishCount;
  final double? pondAreaSqm;
  final String? pondType;
  final int? stockingMinPerCubicMeter;
  final int? stockingMaxPerCubicMeter;
  final DateTime? stockedDate;
  final DateTime? harvestDate;
  final DateTime? createdAt;
  final LatestScanSummary? latestScan;

  const Pond({
    this.id,
    required this.name,
    required this.fishCount,
    this.pondAreaSqm,
    this.pondType,
    this.stockingMinPerCubicMeter,
    this.stockingMaxPerCubicMeter,
    this.stockedDate,
    this.harvestDate,
    this.createdAt,
    this.latestScan,
  });

  factory Pond.fromMap(Map<String, dynamic> map, {String? id}) {
    final rawLatestScan = map['latestScan'];
    return Pond(
      id: id,
      name: (map['name'] as String?) ?? 'Unnamed Pond',
      fishCount: _asInt(map['fishCount']) ?? 0,
      pondAreaSqm: _asDouble(map['pondAreaSqm']),
      pondType: map['pondType'] as String?,
      stockingMinPerCubicMeter: _asInt(map['stockingMinPerCubicMeter']),
      stockingMaxPerCubicMeter: _asInt(map['stockingMaxPerCubicMeter']),
      stockedDate: _asDateTime(map['stockedDate']),
      harvestDate: _asDateTime(map['harvestDate']),
      createdAt: _asDateTime(map['createdAt']),
      latestScan: rawLatestScan is Map
          ? LatestScanSummary.fromMap(Map<String, dynamic>.from(rawLatestScan))
          : null,
    );
  }

  Map<String, dynamic> toMap({bool includeId = false}) {
    final map = <String, dynamic>{
      if (includeId) 'id': id,
      'name': name,
      'fishCount': fishCount,
      'pondAreaSqm': pondAreaSqm,
      'pondType': pondType,
      'stockingMinPerCubicMeter': stockingMinPerCubicMeter,
      'stockingMaxPerCubicMeter': stockingMaxPerCubicMeter,
      'stockedDate': stockedDate,
      'harvestDate': harvestDate,
      'createdAt': createdAt,
      'latestScan': latestScan?.toMap(),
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
