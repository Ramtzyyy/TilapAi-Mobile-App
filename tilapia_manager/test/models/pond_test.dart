import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/pond.dart';

void main() {
  group('Pond', () {
    test('fromMap parses firestore payload with latest scan', () {
      final stockedDate = DateTime(2026, 1, 10);
      final createdAt = DateTime(2026, 1, 1);

      final pond = Pond.fromMap({
        'name': 'Pond A',
        'fishCount': 120,
        'pondType': 'Intensive (Pro)',
        'stockingMinPerCubicMeter': 30,
        'stockingMaxPerCubicMeter': 50,
        'stockedDate': Timestamp.fromDate(stockedDate),
        'createdAt': Timestamp.fromDate(createdAt),
        'latestScan': {
          'scanId': 's-1',
          'size': 15.0,
          'representativeSizeCm': 15.0,
          'confidence': 82.0,
          'stage': 'Grower',
          'stageNumber': 4,
          'feedType': 'Grower pellets',
        },
      }, id: 'p-1');

      expect(pond.id, 'p-1');
      expect(pond.name, 'Pond A');
      expect(pond.fishCount, 120);
      expect(pond.pondType, 'Intensive (Pro)');
      expect(pond.stockingMinPerCubicMeter, 30);
      expect(pond.stockingMaxPerCubicMeter, 50);
      expect(pond.stockedDate, stockedDate);
      expect(pond.createdAt, createdAt);
      expect(pond.latestScan, isNotNull);
      expect(pond.latestScan!.scanId, 's-1');
      expect(pond.latestScan!.stage, 'Grower');
    });

    test('fromMap coerces fishCount and uses safe defaults', () {
      final pond = Pond.fromMap({
        'fishCount': '75',
        'stockedDate': '2026-02-01T00:00:00.000',
      });

      expect(pond.name, 'Unnamed Pond');
      expect(pond.fishCount, 75);
      expect(pond.stockedDate, DateTime(2026, 2, 1));
      expect(pond.latestScan, isNull);
    });

    test('toMap includeId true includes id and nested latestScan', () {
      final pond = Pond.fromMap({
        'name': 'Pond B',
        'fishCount': 30,
        'latestScan': {
          'scanId': 's-2',
          'size': 7.0,
          'representativeSizeCm': 7.0,
          'confidence': 76.0,
          'stage': 'Starter',
          'stageNumber': 3,
          'feedType': 'Small pellets',
        },
      }, id: 'p-2');

      final map = pond.toMap(includeId: true);

      expect(map['id'], 'p-2');
      expect(map['name'], 'Pond B');
      expect(map['fishCount'], 30);
      expect(map['latestScan'], isA<Map<String, dynamic>>());
      expect((map['latestScan'] as Map<String, dynamic>)['scanId'], 's-2');
    });

    test('round-trip keeps key values', () {
      final original = Pond.fromMap({
        'name': 'Pond C',
        'fishCount': 55,
        'pondType': 'Standard',
        'stockingMinPerCubicMeter': 5,
        'stockingMaxPerCubicMeter': 6,
        'stockedDate': DateTime(2026, 3, 1),
        'harvestDate': DateTime(2026, 9, 1),
        'createdAt': DateTime(2026, 2, 28),
        'latestScan': {
          'scanId': 's-3',
          'size': 11.0,
          'representativeSizeCm': 11.0,
          'confidence': 89.0,
          'stage': 'Grower',
          'stageNumber': 4,
          'feedType': 'Grower pellets',
        },
      }, id: 'p-3');

      final parsed = Pond.fromMap(
        original.toMap(includeId: true),
        id: original.id,
      );

      expect(parsed.id, original.id);
      expect(parsed.name, original.name);
      expect(parsed.fishCount, original.fishCount);
      expect(parsed.pondType, original.pondType);
      expect(
        parsed.stockingMinPerCubicMeter,
        original.stockingMinPerCubicMeter,
      );
      expect(
        parsed.stockingMaxPerCubicMeter,
        original.stockingMaxPerCubicMeter,
      );
      expect(parsed.stockedDate, original.stockedDate);
      expect(parsed.harvestDate, original.harvestDate);
      expect(parsed.createdAt, original.createdAt);
      expect(parsed.latestScan?.stage, original.latestScan?.stage);
      expect(parsed.latestScan?.scanId, original.latestScan?.scanId);
    });
  });
}
