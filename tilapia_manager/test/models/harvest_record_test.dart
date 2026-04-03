import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tilapia_manager/models/harvest_record.dart';

void main() {
  group('HarvestRecord', () {
    test('fromMap parses canonical firestore payload', () {
      final harvestDate = DateTime(2026, 4, 1);
      final createdAt = DateTime(2026, 4, 1, 10, 30);

      final record = HarvestRecord.fromMap(
        {
          'fishHarvested': 12,
          'averageWeight': 0.35,
          'totalWeight': 4.2,
          'harvestDate': Timestamp.fromDate(harvestDate),
          'notes': 'batch A',
          'createdAt': Timestamp.fromDate(createdAt),
        },
        id: 'h-1',
      );

      expect(record.id, 'h-1');
      expect(record.fishHarvested, 12);
      expect(record.averageWeight, 0.35);
      expect(record.totalWeight, 4.2);
      expect(record.harvestDate, harvestDate);
      expect(record.notes, 'batch A');
      expect(record.createdAt, createdAt);
    });

    test('fromMap coerces numeric strings and defaults safely', () {
      final record = HarvestRecord.fromMap(
        {
          'fishHarvested': '9',
          'averageWeight': '0.25',
          'totalWeight': '2.25',
          'harvestDate': '2026-03-15T00:00:00.000',
          'notes': null,
          'createdAt': null,
        },
      );

      expect(record.fishHarvested, 9);
      expect(record.averageWeight, 0.25);
      expect(record.totalWeight, 2.25);
      expect(record.harvestDate, DateTime(2026, 3, 15));
      expect(record.notes, '');
      expect(record.createdAt, isNull);
    });

    test('toMap includes fields and omits nulls', () {
      final record = HarvestRecord(
        fishHarvested: 5,
        averageWeight: 0.4,
        totalWeight: 2.0,
        harvestDate: DateTime(2026, 4, 1),
        notes: '',
      );

      final map = record.toMap();

      expect(map['fishHarvested'], 5);
      expect(map['averageWeight'], 0.4);
      expect(map['totalWeight'], 2.0);
      expect(map['harvestDate'], DateTime(2026, 4, 1));
      expect(map['notes'], '');
      expect(map.containsKey('createdAt'), isFalse);
    });

    test('round-trip keeps core values', () {
      final original = HarvestRecord(
        id: 'h-77',
        fishHarvested: 18,
        averageWeight: 0.5,
        totalWeight: 9.0,
        harvestDate: DateTime(2026, 4, 1),
        notes: 'manual check',
        createdAt: DateTime(2026, 4, 1, 8, 0),
      );

      final parsed = HarvestRecord.fromMap(original.toMap(), id: original.id);

      expect(parsed.id, original.id);
      expect(parsed.fishHarvested, original.fishHarvested);
      expect(parsed.averageWeight, original.averageWeight);
      expect(parsed.totalWeight, original.totalWeight);
      expect(parsed.harvestDate, original.harvestDate);
      expect(parsed.notes, original.notes);
      expect(parsed.createdAt, original.createdAt);
    });
  });
}
