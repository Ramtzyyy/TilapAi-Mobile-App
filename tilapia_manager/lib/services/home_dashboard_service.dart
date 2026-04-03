import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/scan_repository.dart';

class HomeDashboardSnapshot {
  const HomeDashboardSnapshot({
    required this.fishCount,
    required this.avgSize,
    required this.feedStage,
    required this.stageLabel,
    required this.pondsWithLatestScan,
    required this.pondsWithStageData,
    required this.weeklyGrowth,
    required this.hasWeeklyGrowthData,
  });

  final int fishCount;
  final double avgSize;
  final String feedStage;
  final String stageLabel;
  final int pondsWithLatestScan;
  final int pondsWithStageData;
  final double weeklyGrowth;
  final bool hasWeeklyGrowthData;
}

class HomeDashboardService {
  HomeDashboardService({
    FirebaseFirestore? firestore,
    ScanRepository? scanRepository,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _scanRepository = scanRepository ?? ScanRepository();

  final FirebaseFirestore _firestore;
  final ScanRepository _scanRepository;

  Future<void> backfillLatestScanSummaries(String uid) {
    return _scanRepository.backfillLatestScanSummaries(uid);
  }

  Future<HomeDashboardSnapshot> loadDashboard(String uid) async {
    final snapshot = await runWithRetry(
      () => _firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .orderBy('createdAt', descending: false)
          .get(),
    );

    int totalFish = 0;
    double totalSize = 0;
    int latestScanCount = 0;
    final Map<String, int> stageCounts = {};
    final Map<String, int> stageNumbers = {};

    for (final doc in snapshot.docs) {
      final pond = Pond.fromMap(doc.data(), id: doc.id);
      totalFish += pond.fishCount;

      final latestScan = pond.latestScan;
      if (latestScan == null) {
        continue;
      }

      totalSize += latestScan.size;
      latestScanCount++;

      final stage = latestScan.stage.trim();
      if (stage.isEmpty) {
        continue;
      }

      stageCounts[stage] = (stageCounts[stage] ?? 0) + 1;
      final stageNumber = latestScan.stageNumber;
      if (stageNumber > 0) {
        stageNumbers[stage] = stageNumber;
      }
    }

    String dominantStage = 'No scans';
    int dominantStageCount = 0;

    for (final entry in stageCounts.entries) {
      if (entry.value > dominantStageCount) {
        dominantStage = entry.key;
        dominantStageCount = entry.value;
      }
    }

    final dominantStageNumber = stageNumbers[dominantStage];
    final stageLabel = dominantStageCount > 0
        ? (dominantStageNumber != null
              ? 'Stage $dominantStageNumber • $dominantStageCount pond${dominantStageCount > 1 ? 's' : ''}'
              : '$dominantStageCount pond${dominantStageCount > 1 ? 's' : ''}')
        : 'Tap to view per-pond stages';

    final weeklyGrowth = await _computeWeeklyGrowth(uid, snapshot.docs);
    final avgSize = latestScanCount > 0 ? totalSize / latestScanCount : 0.0;

    return HomeDashboardSnapshot(
      fishCount: totalFish,
      avgSize: avgSize,
      feedStage: dominantStage,
      stageLabel: stageLabel,
      pondsWithLatestScan: latestScanCount,
      pondsWithStageData: dominantStageCount,
      weeklyGrowth: weeklyGrowth ?? 0,
      hasWeeklyGrowthData: weeklyGrowth != null,
    );
  }

  Future<List<Pond>> loadPondsForFeedStages(String uid) async {
    final pondsSnapshot = await runWithRetry(
      () => _firestore
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .orderBy('name')
          .get(),
    );

    return pondsSnapshot.docs
        .map((doc) => Pond.fromMap(doc.data(), id: doc.id))
        .toList(growable: false);
  }

  double? _parseNumeric(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  DateTime? _parseDateTime(dynamic value) {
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

  Future<double?> _computeWeeklyGrowth(
    String uid,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> pondDocs,
  ) async {
    if (pondDocs.isEmpty) {
      return null;
    }

    final now = DateTime.now();
    final currentWindowStart = now.subtract(const Duration(days: 7));
    final previousWindowStart = now.subtract(const Duration(days: 14));

    double currentTotal = 0;
    int currentCount = 0;
    double previousTotal = 0;
    int previousCount = 0;

    for (final pondDoc in pondDocs) {
      final scansSnapshot = await runWithRetry(
        () => _firestore
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .doc(pondDoc.id)
            .collection('scans')
            .where(
              'scannedAt',
              isGreaterThanOrEqualTo: Timestamp.fromDate(previousWindowStart),
            )
            .orderBy('scannedAt', descending: true)
            .get(),
      );

      for (final scanDoc in scansSnapshot.docs) {
        final scanData = scanDoc.data();
        final size = _parseNumeric(scanData['size']);
        final scannedAt = _parseDateTime(scanData['scannedAt']);

        if (size == null || scannedAt == null) {
          continue;
        }

        if (scannedAt.isAfter(currentWindowStart) ||
            scannedAt.isAtSameMomentAs(currentWindowStart)) {
          currentTotal += size;
          currentCount++;
        } else {
          previousTotal += size;
          previousCount++;
        }
      }
    }

    if (currentCount == 0 || previousCount == 0) {
      return null;
    }

    final previousAvg = previousTotal / previousCount;
    if (previousAvg <= 0) {
      return null;
    }

    final currentAvg = currentTotal / currentCount;
    return ((currentAvg - previousAvg) / previousAvg) * 100;
  }
}
