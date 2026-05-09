import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/services/ai_assistant_service.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key, this.openFeedCostTools = false});

  final bool openFeedCostTools;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _selectedIndex = 2; // Analytics tab is selected
  final AiAssistantService _aiAssistantService = AiAssistantService();

  static const Map<String, int> _stageEndDay = {
    'fry': 16,
    'frymash': 16,
    'booster': 46,
    'starter': 79,
    'grower': 114,
    'finisher': 149,
  };

  static const Map<String, List<int>> _harvestRangeByStage = {
    'fry': [133, 148],
    'frymash': [133, 148],
    'booster': [103, 133],
    'starter': [65, 70],
    'grower': [33, 38],
    'finisher': [0, 35],
  };

  // Controllers for input fields
  final TextEditingController _fryMashKgController = TextEditingController();
  final TextEditingController _boosterKgController = TextEditingController();
  final TextEditingController _starterKgController = TextEditingController();
  final TextEditingController _growerKgController = TextEditingController();
  final TextEditingController _finisherKgController = TextEditingController();

  // Price per kg for each feed type (in Philippine Peso) - Now editable!
  double fryMashPrice = 15.0;
  double boosterPrice = 16.0;
  double starterPrice = 15.75;
  double growerPrice = 15.0;
  double finisherPrice = 16.0;

  // Calculated costs
  double fryMashCost = 0;
  double boosterCost = 0;
  double starterCost = 0;
  double growerCost = 0;
  double finisherCost = 0;
  double totalCost = 0;

  // Pond selection
  List<Map<String, String>> _ponds = [];
  String? _selectedPondId;
  String? _selectedPondName;
  String? _historyPondId; // Filter for history
  bool _showFeedCostTools = false;

  // Lightweight decision metrics
  bool _decisionLoading = true;
  String _fastestPondLabel = 'No scan data yet';
  String _harvestEtaLabel = 'Need more stage scans';
  String _underperformingPondLabel = 'No scan data yet';
  List<Pond> _pondModels = const [];
  bool _weeklySummaryLoading = false;
  String? _weeklySummaryText;
  String? _weeklySummaryError;
  DateTime? _weeklySummaryUpdatedAt;
  bool _weeklySummaryWasCached = false;
  int _stagnationAlertCount = 0;
  List<String> _stagnationPonds = const [];
  final Map<String, double> _feedTypeSpend = {
    'Fry Mash': 0,
    'Booster': 0,
    'Starter': 0,
    'Grower': 0,
    'Finisher': 0,
  };
  double _feedSpendRecent = 0;

  @override
  void initState() {
    super.initState();
    _showFeedCostTools = widget.openFeedCostTools;
    _loadPonds();
  }

  Future<void> _loadPonds() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .orderBy('name')
        .get();

    final ponds = snapshot.docs
        .map((doc) => Pond.fromMap(doc.data(), id: doc.id))
        .toList(growable: false);

    // Keep this bounded so analytics remains responsive on lower-end devices.
    final historySnapshot = await FirebaseFirestore.instance
        .collection('feedHistory')
        .where('uid', isEqualTo: uid)
        .limit(180)
        .get();

    final now = DateTime.now();
    String fastestName = 'No scan data yet';
    double bestScore = -1;
    String underperformingName = 'No scan data yet';
    String? underperformingStage;
    int? underperformingEndDay;
    int? underperformingDayIndex;
    int maxOverdueDays = 0;
    bool hasEligibleStage = false;
    bool hasOverdue = false;
    int maxStageNumber = 0;
    String? maxStageLabel;
    final List<String> stagnationNames = [];
    int stageCount = 0;
    int stageSum = 0;

    for (final pond in ponds) {
      final latest = pond.latestScan;

      // Check for ponds with no scan history (never scanned)
      if (latest == null || latest.scannedAt == null) {
        stagnationNames.add(pond.name);
        continue;
      }

      final stage = latest.stageNumber;
      if (stage > 0) {
        stageCount++;
        stageSum += stage;
        if (stage > maxStageNumber) {
          maxStageNumber = stage;
          maxStageLabel = latest.stage;
        }
      }

      final baseDate =
          pond.stockedDate ?? pond.createdAt ?? latest.scannedAt ?? now;
      final ageDays = now.difference(baseDate).inDays;
      final safeDays = ageDays <= 0 ? 1 : ageDays;
      final growthScore = latest.size / safeDays;

      if (growthScore > bestScore) {
        bestScore = growthScore;
        fastestName = pond.name;
      }
      final pondId = pond.id;
      if (pondId != null) {
        final firstScanDate =
            await _loadFirstScanDate(uid, pondId) ?? latest.scannedAt;
        if (firstScanDate != null) {
          final stageKey = _normalizeStageKey(latest.stage);
          final endDay = _stageEndDay[stageKey];
          if (endDay != null) {
            hasEligibleStage = true;
            int dayIndex = now.difference(firstScanDate).inDays + 1;
            if (dayIndex < 1) {
              dayIndex = 1;
            }
            if (dayIndex > endDay) {
              hasOverdue = true;
              final overdueDays = dayIndex - endDay;
              if (overdueDays > maxOverdueDays) {
                maxOverdueDays = overdueDays;
                underperformingName = pond.name;
                underperformingStage = latest.stage;
                underperformingEndDay = endDay;
                underperformingDayIndex = dayIndex;
              }
            }
          }
        }
      }

      final lastScanAgeDays = now.difference(latest.scannedAt!).inDays;
      if (lastScanAgeDays >= 14) {
        stagnationNames.add(pond.name);
      }
    }

    if (!hasEligibleStage) {
      underperformingName = 'Need more scans';
    } else if (!hasOverdue) {
      underperformingName = 'On track';
    } else if (underperformingStage != null &&
        underperformingEndDay != null &&
        underperformingDayIndex != null) {
      underperformingName =
          'Overdue: $underperformingName (${underperformingStage!} > day ${underperformingEndDay!}, day ${underperformingDayIndex!})';
    }

    String harvestEtaLabel = 'Need more stage scans';
    if (stageCount > 0 && maxStageLabel != null) {
      final stageKey = _normalizeStageKey(maxStageLabel!);
      final range = _harvestRangeByStage[stageKey];
      if (range != null) {
        final minDate = now.add(Duration(days: range.first));
        final maxDate = now.add(Duration(days: range.last));
        harvestEtaLabel = '${_formatDate(minDate)} - ${_formatDate(maxDate)}';
      }
    }

    final spend = <String, double>{
      'Fry Mash': 0,
      'Booster': 0,
      'Starter': 0,
      'Grower': 0,
      'Finisher': 0,
    };
    double recentSpend = 0;

    for (final doc in historySnapshot.docs) {
      final data = doc.data();
      final fryMash = _asDouble(data['fryMash']);
      final booster = _asDouble(data['booster']);
      final starter = _asDouble(data['starter']);
      final grower = _asDouble(data['grower']);
      final finisher = _asDouble(data['finisher']);

      final fryMashPrice = _asDouble(data['fryMashPrice']);
      final boosterPrice = _asDouble(data['boosterPrice']);
      final starterPrice = _asDouble(data['starterPrice']);
      final growerPrice = _asDouble(data['growerPrice']);
      final finisherPrice = _asDouble(data['finisherPrice']);

      final fryMashSpend = fryMash * fryMashPrice;
      final boosterSpend = booster * boosterPrice;
      final starterSpend = starter * starterPrice;
      final growerSpend = grower * growerPrice;
      final finisherSpend = finisher * finisherPrice;
      final computedTotal =
          fryMashSpend +
          boosterSpend +
          starterSpend +
          growerSpend +
          finisherSpend;

      spend['Fry Mash'] = (spend['Fry Mash'] ?? 0) + fryMashSpend;
      spend['Booster'] = (spend['Booster'] ?? 0) + boosterSpend;
      spend['Starter'] = (spend['Starter'] ?? 0) + starterSpend;
      spend['Grower'] = (spend['Grower'] ?? 0) + growerSpend;
      spend['Finisher'] = (spend['Finisher'] ?? 0) + finisherSpend;

      final savedTotal = _asDouble(data['total']);
      recentSpend += savedTotal > 0 ? savedTotal : computedTotal;
    }

    if (mounted) {
      setState(() {
        _pondModels = ponds;
        _ponds = snapshot.docs.map((doc) {
          final data = doc.data();
          return {'id': doc.id, 'name': (data['name'] ?? 'Unnamed') as String};
        }).toList();
        _fastestPondLabel = fastestName;
        _underperformingPondLabel = underperformingName;
        _harvestEtaLabel = harvestEtaLabel;
        _stagnationPonds = stagnationNames.take(3).toList(growable: false);
        _stagnationAlertCount = stagnationNames.length;
        _feedTypeSpend
          ..clear()
          ..addAll(spend);
        _feedSpendRecent = recentSpend;
        _decisionLoading = false;
      });
    }

    _generateWeeklySummary();
  }

  double _asDouble(dynamic value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value) ?? 0;
    }
    return 0;
  }

  DateTime? _asDateTime(dynamic value) {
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

  String _normalizeStageKey(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  }

  Future<DateTime?> _loadFirstScanDate(String uid, String pondId) async {
    final scansRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .doc(pondId)
        .collection('scans')
        .orderBy('scannedAt', descending: false)
        .limit(1);

    try {
      var snapshot = await scansRef.get(const GetOptions(source: Source.cache));
      if (snapshot.docs.isEmpty) {
        snapshot = await scansRef.get();
      }
      if (snapshot.docs.isEmpty) {
        return null;
      }
      final data = snapshot.docs.first.data();
      return _asDateTime(data['scannedAt']);
    } catch (_) {
      return null;
    }
  }

  String _formatPeso(double amount) => '₱${amount.toStringAsFixed(0)}';

  String _formatSummaryUpdatedAt(DateTime time) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '${time.month}/${time.day} $hh:$mm';
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
  }

  Future<Map<String, dynamic>> _buildWeeklySummaryMetrics() async {
    final now = DateTime.now();
    final pondCount = _pondModels.length;
    final totalFishCount = _pondModels.fold<int>(
      0,
      (sum, pond) => sum + pond.fishCount,
    );
    int scansCompleted = 0;

    final recentScans = <Map<String, dynamic>>[];
    final pondsNotRecentlyScanned = <String>[];
    final nearHarvestPonds = <Map<String, dynamic>>[];

    for (final pond in _pondModels) {
      final scan = pond.latestScan;
      if (scan == null || scan.scannedAt == null) {
        pondsNotRecentlyScanned.add(pond.name);
        continue;
      }

      scansCompleted += 1;

      final daysSinceScan = now.difference(scan.scannedAt!).inDays;
      if (daysSinceScan >= 10) {
        pondsNotRecentlyScanned.add(pond.name);
      }

      recentScans.add({
        'pondName': pond.name,
        'stage': scan.stage,
        'confidence': scan.confidence,
        'daysSinceScan': daysSinceScan,
      });

      if (scan.stage.toLowerCase() == 'finisher' || scan.stageNumber >= 5) {
        nearHarvestPonds.add({
          'pondName': pond.name,
          'stage': scan.stage,
          'confidence': scan.confidence,
          'daysSinceScan': daysSinceScan,
        });
      }
    }

    recentScans.sort((a, b) {
      final left = a['daysSinceScan'] as int;
      final right = b['daysSinceScan'] as int;
      return left.compareTo(right);
    });

    final highestFeedCosts = <Map<String, dynamic>>[];
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        final feedSnapshot = await FirebaseFirestore.instance
            .collection('feedHistory')
            .where('uid', isEqualTo: uid)
            .orderBy('date', descending: true)
            .limit(80)
            .get();

        final stageCost = <String, double>{};
        for (final doc in feedSnapshot.docs) {
          final data = doc.data();
          final entries = {
            'Fry Mash':
                _asDouble(data['fryMash']) * _asDouble(data['fryMashPrice']),
            'Booster':
                _asDouble(data['booster']) * _asDouble(data['boosterPrice']),
            'Starter':
                _asDouble(data['starter']) * _asDouble(data['starterPrice']),
            'Grower':
                _asDouble(data['grower']) * _asDouble(data['growerPrice']),
            'Finisher':
                _asDouble(data['finisher']) * _asDouble(data['finisherPrice']),
          };

          entries.forEach((stage, value) {
            stageCost[stage] = (stageCost[stage] ?? 0) + value;
          });
        }

        final sorted = stageCost.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        for (final entry in sorted.take(5)) {
          highestFeedCosts.add({
            'feedType': entry.key,
            'cost': double.parse(entry.value.toStringAsFixed(2)),
          });
        }
      }
    } catch (_) {
      // Continue even if feed-cost metrics query fails.
    }

    return {
      'pondCount': pondCount,
      'totalFishCount': totalFishCount,
      'scansCompleted': scansCompleted,
      'recentScans': recentScans.take(8).toList(growable: false),
      'highestFeedCosts': highestFeedCosts,
      'pondsNotRecentlyScanned': pondsNotRecentlyScanned
          .take(10)
          .toList(growable: false),
      'nearHarvestPonds': nearHarvestPonds.take(10).toList(growable: false),
      'nearHarvestCount': nearHarvestPonds.length,
    };
  }

  Future<void> _generateWeeklySummary() async {
    if (_weeklySummaryLoading) {
      return;
    }

    setState(() {
      _weeklySummaryLoading = true;
      _weeklySummaryError = null;
    });

    try {
      final metrics = await _buildWeeklySummaryMetrics();
      final result = await _aiAssistantService.weeklySummary(metrics);

      if (!mounted) {
        return;
      }

      setState(() {
        _weeklySummaryText = result.text;
        _weeklySummaryWasCached = result.cached;
        _weeklySummaryUpdatedAt = DateTime.now();
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _weeklySummaryError = 'Weekly summary unavailable. Try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _weeklySummaryLoading = false;
        });
      }
    }
  }

  Widget _buildDecisionCard({
    required IconData icon,
    required String title,
    required String value,
    required Color color,
    String? subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1A1A),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDecisionDashboardSection() {
    final topFeedType = _feedTypeSpend.entries.fold<MapEntry<String, double>>(
      const MapEntry('Fry Mash', 0),
      (best, entry) => entry.value > best.value ? entry : best,
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.insights,
                  color: Color(0xFF2E7D32),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Farm Decision Dashboard',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Simple and practical metrics for daily decisions.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 16),
          if (_decisionLoading)
            const Center(child: CircularProgressIndicator())
          else ...[
            Row(
              children: [
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.rocket_launch,
                    title: 'Fastest Growth Pond',
                    value: _fastestPondLabel,
                    color: const Color(0xFF0066CC),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.event,
                    title: 'Expected Harvest (est.)',
                    value: _harvestEtaLabel,
                    color: const Color(0xFF00B4D8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.trending_down,
                    title: 'Underperforming Pond',
                    value: _underperformingPondLabel,
                    color: const Color(0xFFEF6C00),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.warning_amber,
                    title: '14-Day Scan Alert',
                    value: _stagnationAlertCount.toString(),
                    color: const Color(0xFFC62828),
                    subtitle: _stagnationPonds.isEmpty
                        ? 'All ponds scanned within 14 days'
                        : 'Need scan: ${_stagnationPonds.join(', ')}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.pie_chart,
                    title: 'Top Feed Cost Stage',
                    value: topFeedType.key,
                    color: const Color(0xFF6A1B9A),
                    subtitle: _formatPeso(topFeedType.value),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDecisionCard(
                    icon: Icons.payments,
                    title: 'Recent Feed Spend',
                    value: _formatPeso(_feedSpendRecent),
                    color: const Color(0xFF2E7D32),
                    subtitle:
                        'From last ${_feedTypeSpend.values.any((v) => v > 0) ? '180' : '0'} records',
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _showFeedCostTools = !_showFeedCostTools;
                });
              },
              icon: Icon(
                _showFeedCostTools ? Icons.visibility_off : Icons.calculate,
              ),
              label: Text(
                _showFeedCostTools
                    ? 'Hide Feed Cost Tools'
                    : 'Open Feed Cost Tools',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0066CC),
                side: BorderSide(
                  color: const Color(0xFF0066CC).withOpacity(0.35),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _calculateCosts() {
    setState(() {
      // Parse input and calculate costs
      double fryMashKg = double.tryParse(_fryMashKgController.text) ?? 0;
      double boosterKg = double.tryParse(_boosterKgController.text) ?? 0;
      double starterKg = double.tryParse(_starterKgController.text) ?? 0;
      double growerKg = double.tryParse(_growerKgController.text) ?? 0;
      double finisherKg = double.tryParse(_finisherKgController.text) ?? 0;

      fryMashCost = fryMashKg * fryMashPrice;
      boosterCost = boosterKg * boosterPrice;
      starterCost = starterKg * starterPrice;
      growerCost = growerKg * growerPrice;
      finisherCost = finisherKg * finisherPrice;
      totalCost =
          fryMashCost + boosterCost + starterCost + growerCost + finisherCost;
    });
  }

  Future<void> _saveToHistory() async {
    if (totalCost <= 0) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Please sign in to save history'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
      return;
    }

    if (_selectedPondId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Please select a pond first'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
      return;
    }

    final now = DateTime.now();
    final data = {
      'date': Timestamp.fromDate(now),
      'fryMash': double.tryParse(_fryMashKgController.text) ?? 0,
      'booster': double.tryParse(_boosterKgController.text) ?? 0,
      'starter': double.tryParse(_starterKgController.text) ?? 0,
      'grower': double.tryParse(_growerKgController.text) ?? 0,
      'finisher': double.tryParse(_finisherKgController.text) ?? 0,
      'fryMashPrice': fryMashPrice,
      'boosterPrice': boosterPrice,
      'starterPrice': starterPrice,
      'growerPrice': growerPrice,
      'finisherPrice': finisherPrice,
      'total': totalCost,
      'uid': uid,
      'pondId': _selectedPondId,
      'pondName': _selectedPondName,
    };

    try {
      await FirebaseFirestore.instance.collection('feedHistory').add(data);

      // No need to manually update feedHistory - StreamBuilder will handle it

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Feed cost saved to history!'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }

      _clearInputs();
    } catch (e) {
      debugPrint('Failed to save feed history: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to save. Try again.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  void _clearInputs() {
    _fryMashKgController.clear();
    _boosterKgController.clear();
    _starterKgController.clear();
    _growerKgController.clear();
    _finisherKgController.clear();
    setState(() {
      fryMashCost = 0;
      boosterCost = 0;
      starterCost = 0;
      growerCost = 0;
      finisherCost = 0;
      totalCost = 0;
      _selectedPondId = null;
      _selectedPondName = null;
    });
  }

  void _showPondPicker({required bool isForCalculator}) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isForCalculator ? 'Select Pond' : 'Filter by Pond',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (!isForCalculator)
                ListTile(
                  leading: const Icon(
                    Icons.all_inclusive,
                    color: Color(0xFF0066CC),
                  ),
                  title: const Text('All Ponds'),
                  trailing: _historyPondId == null
                      ? const Icon(Icons.check, color: Color(0xFF0066CC))
                      : null,
                  onTap: () {
                    setState(() => _historyPondId = null);
                    Navigator.pop(context);
                  },
                ),
              if (_ponds.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'No ponds yet. Create a pond first.',
                    style: TextStyle(color: Colors.grey[500], fontSize: 14),
                  ),
                )
              else
                ...(_ponds.map(
                  (pond) => ListTile(
                    leading: const Icon(Icons.water, color: Color(0xFF0066CC)),
                    title: Text(pond['name']!),
                    trailing:
                        (isForCalculator
                            ? _selectedPondId == pond['id']
                            : _historyPondId == pond['id'])
                        ? const Icon(Icons.check, color: Color(0xFF0066CC))
                        : null,
                    onTap: () {
                      setState(() {
                        if (isForCalculator) {
                          _selectedPondId = pond['id'];
                          _selectedPondName = pond['name'];
                        } else {
                          _historyPondId = pond['id'];
                        }
                      });
                      Navigator.pop(context);
                    },
                  ),
                )),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  Stream<QuerySnapshot> _buildHistoryStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    Query query = FirebaseFirestore.instance
        .collection('feedHistory')
        .where('uid', isEqualTo: uid);
    if (_historyPondId != null) {
      query = query.where('pondId', isEqualTo: _historyPondId);
    }
    return query.snapshots();
  }

  void _editPrice(String feedType, double currentPrice) {
    TextEditingController priceController = TextEditingController(
      text: currentPrice.toStringAsFixed(2),
    );

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F2FD),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.edit,
                  color: Color(0xFF0066CC),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Edit $feedType Price',
                style: const TextStyle(fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter price per kilogram:',
                style: TextStyle(fontSize: 14, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: priceController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  prefixText: '₱ ',
                  suffixText: '/kg',
                  hintText: '0.00',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.grey[300]!),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF0066CC),
                      width: 2,
                    ),
                  ),
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () {
                double? newPrice = double.tryParse(priceController.text);
                if (newPrice != null && newPrice > 0) {
                  setState(() {
                    switch (feedType) {
                      case 'Fry Mash':
                        fryMashPrice = newPrice;
                        break;
                      case 'Booster':
                        boosterPrice = newPrice;
                        break;
                      case 'Starter':
                        starterPrice = newPrice;
                        break;
                      case 'Grower':
                        growerPrice = newPrice;
                        break;
                      case 'Finisher':
                        finisherPrice = newPrice;
                        break;
                    }
                    _calculateCosts(); // Recalculate with new price
                  });
                  Navigator.pop(context);

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '$feedType price updated to ₱${newPrice.toStringAsFixed(2)}/kg',
                        ),
                        backgroundColor: const Color(0xFF4CAF50),
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                } else {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Please enter a valid price'),
                        backgroundColor: Colors.red,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    );
                  }
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0066CC),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  void _onNavBarTap(int index) {
    setState(() {
      _selectedIndex = index;
    });

    switch (index) {
      case 0:
        Navigator.pushReplacementNamed(context, '/home');
        break;
      case 1:
        Navigator.pushNamed(context, '/scan');
        break;
      case 2:
        // Already on Analytics
        break;
      case 3:
        Navigator.pushNamed(context, '/profile');
        break;
    }
  }

  @override
  void dispose() {
    _fryMashKgController.dispose();
    _boosterKgController.dispose();
    _starterKgController.dispose();
    _growerKgController.dispose();
    _finisherKgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.topRight,
            colors: [Color(0xFF0066CC), Color(0xFF00B4D8)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Header Section
              const Padding(
                padding: EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Farm Analytics',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Decision insights + feed cost tools',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),

              // Main Content Area
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30),
                      topRight: Radius.circular(30),
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDecisionDashboardSection(),
                        const SizedBox(height: 20),
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F7FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF0066CC).withOpacity(0.2),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.summarize,
                                    color: Color(0xFF0066CC),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Weekly AI Summary',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1A1A1A),
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton(
                                    onPressed: _weeklySummaryLoading
                                        ? null
                                        : _generateWeeklySummary,
                                    child: Text(
                                      _weeklySummaryLoading
                                          ? 'Loading...'
                                          : 'Refresh',
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                _weeklySummaryText ??
                                    _weeklySummaryError ??
                                    'Generating summary from pond count, fish total, recent scans, and feed costs...',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _weeklySummaryError == null
                                      ? const Color(0xFF334455)
                                      : Colors.red[700],
                                  height: 1.4,
                                ),
                              ),
                              if (_weeklySummaryUpdatedAt != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Updated: ${_formatSummaryUpdatedAt(_weeklySummaryUpdatedAt!)}${_weeklySummaryWasCached ? ' (cached)' : ''}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        if (_showFeedCostTools) ...[
                          // Feed Calculator Card
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.05),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE3F2FD),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.calculate,
                                        color: Color(0xFF0066CC),
                                        size: 24,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    const Text(
                                      'Feed Cost Calculator',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF1A1A1A),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                const Text(
                                  'Select pond:',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                GestureDetector(
                                  onTap: () =>
                                      _showPondPicker(isForCalculator: true),
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: _selectedPondId != null
                                            ? const Color(0xFF0066CC)
                                            : Colors.grey[300]!,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      color: _selectedPondId != null
                                          ? const Color(0xFFF3F7FF)
                                          : Colors.white,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.water,
                                          size: 20,
                                          color: _selectedPondId != null
                                              ? const Color(0xFF0066CC)
                                              : Colors.grey,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            _selectedPondName ??
                                                'Tap to select a pond',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight:
                                                  _selectedPondId != null
                                                  ? FontWeight.w600
                                                  : FontWeight.normal,
                                              color: _selectedPondId != null
                                                  ? const Color(0xFF0066CC)
                                                  : Colors.grey,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.arrow_drop_down,
                                          color: _selectedPondId != null
                                              ? const Color(0xFF0066CC)
                                              : Colors.grey,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'Enter the amount of feed (kg) used:',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey,
                                  ),
                                ),
                                const SizedBox(height: 16),

                                // Feed Input Fields
                                _buildFeedInput(
                                  'Fry Mash',
                                  _fryMashKgController,
                                  fryMashPrice,
                                  fryMashCost,
                                ),
                                const SizedBox(height: 12),
                                _buildFeedInput(
                                  'Booster',
                                  _boosterKgController,
                                  boosterPrice,
                                  boosterCost,
                                ),
                                const SizedBox(height: 12),
                                _buildFeedInput(
                                  'Starter',
                                  _starterKgController,
                                  starterPrice,
                                  starterCost,
                                ),
                                const SizedBox(height: 12),
                                _buildFeedInput(
                                  'Grower',
                                  _growerKgController,
                                  growerPrice,
                                  growerCost,
                                ),
                                const SizedBox(height: 12),
                                _buildFeedInput(
                                  'Finisher',
                                  _finisherKgController,
                                  finisherPrice,
                                  finisherCost,
                                ),

                                const SizedBox(height: 20),

                                // Calculate Button
                                SizedBox(
                                  width: double.infinity,
                                  height: 50,
                                  child: ElevatedButton(
                                    onPressed: _calculateCosts,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0066CC),
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      elevation: 0,
                                    ),
                                    child: const Text(
                                      'Calculate Total Cost',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 20),

                          // Total Cost Display (only show when calculated)
                          if (totalCost > 0) ...[
                            Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFF0066CC),
                                    Color(0xFF00B4D8),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(
                                      0xFF0066CC,
                                    ).withOpacity(0.3),
                                    blurRadius: 20,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  const Text(
                                    'Total Feed Cost',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '₱${totalCost.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 40,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      letterSpacing: -1,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      onPressed: _saveToHistory,
                                      icon: const Icon(Icons.save, size: 20),
                                      label: const Text('Save to History'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(
                                          0xFF0066CC,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 20),
                          ],

                          // History Section
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Feed Cost History',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1A1A1A),
                                ),
                              ),
                              GestureDetector(
                                onTap: () =>
                                    _showPondPicker(isForCalculator: false),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3F7FF),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(
                                        0xFF0066CC,
                                      ).withOpacity(0.3),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.filter_list,
                                        size: 16,
                                        color: Color(0xFF0066CC),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _historyPondId == null
                                            ? 'All Ponds'
                                            : _ponds.firstWhere(
                                                    (p) =>
                                                        p['id'] ==
                                                        _historyPondId,
                                                    orElse: () => {
                                                      'id': '',
                                                      'name': 'All Ponds',
                                                    },
                                                  )['name'] ??
                                                  'All Ponds',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0066CC),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.arrow_drop_down,
                                        size: 18,
                                        color: Color(0xFF0066CC),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // History List with StreamBuilder for real-time updates
                          StreamBuilder<QuerySnapshot>(
                            stream: _buildHistoryStream(),
                            builder: (context, snapshot) {
                              if (snapshot.hasError) {
                                return Container(
                                  padding: const EdgeInsets.all(40),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Center(
                                    child: Column(
                                      children: [
                                        Icon(
                                          Icons.error_outline,
                                          size: 60,
                                          color: Colors.red[300],
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'Error loading history',
                                          style: TextStyle(
                                            fontSize: 16,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          snapshot.error.toString().contains(
                                                'index',
                                              )
                                              ? 'Database index required. Check console.'
                                              : 'Please try again later',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.grey[500],
                                          ),
                                          textAlign: TextAlign.center,
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              if (snapshot.connectionState ==
                                  ConnectionState.waiting) {
                                return Container(
                                  padding: const EdgeInsets.all(40),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                );
                              }

                              if (!snapshot.hasData ||
                                  snapshot.data!.docs.isEmpty) {
                                return Container(
                                  padding: const EdgeInsets.all(40),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Center(
                                    child: Column(
                                      children: [
                                        Icon(
                                          Icons.history,
                                          size: 60,
                                          color: Colors.grey[300],
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'No history yet',
                                          style: TextStyle(
                                            fontSize: 16,
                                            color: Colors.grey[600],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }

                              // Convert snapshot to list of feed history records
                              final feedHistory = snapshot.data!.docs.map((
                                doc,
                              ) {
                                final data = doc.data() as Map<String, dynamic>;
                                return {
                                  'id': doc.id,
                                  'date': (data['date'] as Timestamp).toDate(),
                                  'fryMash': (data['fryMash'] ?? 0).toDouble(),
                                  'booster': (data['booster'] ?? 0).toDouble(),
                                  'starter': (data['starter'] ?? 0).toDouble(),
                                  'grower': (data['grower'] ?? 0).toDouble(),
                                  'finisher': (data['finisher'] ?? 0)
                                      .toDouble(),
                                  'fryMashPrice': (data['fryMashPrice'] ?? 15.0)
                                      .toDouble(),
                                  'boosterPrice': (data['boosterPrice'] ?? 16.0)
                                      .toDouble(),
                                  'starterPrice':
                                      (data['starterPrice'] ?? 15.75)
                                          .toDouble(),
                                  'growerPrice': (data['growerPrice'] ?? 15.0)
                                      .toDouble(),
                                  'finisherPrice':
                                      (data['finisherPrice'] ?? 16.0)
                                          .toDouble(),
                                  'total': (data['total'] ?? 0).toDouble(),
                                  'pondName': data['pondName'] as String?,
                                };
                              }).toList();

                              // Sort by date descending (most recent first)
                              feedHistory.sort(
                                (a, b) => (b['date'] as DateTime).compareTo(
                                  a['date'] as DateTime,
                                ),
                              );

                              return Column(
                                children: feedHistory
                                    .map((record) => _buildHistoryCard(record))
                                    .toList(),
                              );
                            },
                          ),

                          const SizedBox(height: 20),
                        ] else
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE3F2FD),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Text(
                              'Feed cost calculator is hidden to keep this dashboard focused. Tap "Open Feed Cost Tools" above when needed.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF0D47A1),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: _onNavBarTap,
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.white,
          selectedItemColor: const Color(0xFF0066CC),
          unselectedItemColor: Colors.grey,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 12,
          ),
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.camera_alt_outlined),
              activeIcon: Icon(Icons.camera_alt),
              label: 'Scan',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_outlined),
              activeIcon: Icon(Icons.bar_chart),
              label: 'Analytics',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedInput(
    String feedType,
    TextEditingController controller,
    double pricePerKg,
    double calculatedCost,
  ) {
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                feedType,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A1A),
                ),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onTap: () => _editPrice(feedType, pricePerKg),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F7FF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFF0066CC).withOpacity(0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '₱${pricePerKg.toStringAsFixed(2)}/kg',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF0066CC),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.edit,
                        size: 12,
                        color: Color(0xFF0066CC),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 1,
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
            ],
            decoration: InputDecoration(
              hintText: '0',
              suffixText: 'kg',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: Colors.grey[300]!),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(
                  color: Color(0xFF0066CC),
                  width: 2,
                ),
              ),
            ),
            onChanged: (value) => _calculateCosts(),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 80,
          child: Text(
            '₱${calculatedCost.toStringAsFixed(0)}',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0066CC),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _deleteHistoryItem(String? docId) async {
    if (docId == null) {
      // No document ID, nothing to delete
      return;
    }

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Entry'),
        content: const Text(
          'Are you sure you want to delete this calculation?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (shouldDelete != true) return;

    try {
      await FirebaseFirestore.instance
          .collection('feedHistory')
          .doc(docId)
          .delete();

      // No need to manually update feedHistory - StreamBuilder will handle it

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Entry deleted successfully'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to delete entry: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to delete. Try again.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }

  Widget _buildHistoryCard(Map<String, dynamic> record) {
    DateTime date = record['date'];
    String dateStr = '${date.month}/${date.day}/${date.year}';
    String? pondName = record['pondName'] as String?;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3F2FD),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.calendar_today,
                        color: Color(0xFF0066CC),
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateStr,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1A1A1A),
                            ),
                          ),
                          if (pondName != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              pondName,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF0066CC),
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '₱${record['total'].toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0066CC),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    iconSize: 20,
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => _deleteHistoryItem(record['id']),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),
          _buildHistoryItem(
            'Fry Mash',
            record['fryMash'],
            record['fryMashPrice'] ?? fryMashPrice,
          ),
          _buildHistoryItem(
            'Booster',
            record['booster'],
            record['boosterPrice'] ?? boosterPrice,
          ),
          _buildHistoryItem(
            'Starter',
            record['starter'],
            record['starterPrice'] ?? starterPrice,
          ),
          _buildHistoryItem(
            'Grower',
            record['grower'],
            record['growerPrice'] ?? growerPrice,
          ),
          _buildHistoryItem(
            'Finisher',
            record['finisher'],
            record['finisherPrice'] ?? finisherPrice,
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryItem(String name, double kg, double pricePerKg) {
    if (kg == 0) return const SizedBox.shrink();

    double cost = kg * pricePerKg;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '$name:',
            style: const TextStyle(fontSize: 14, color: Colors.grey),
          ),
          Text(
            '${kg.toStringAsFixed(0)} kg × ₱${pricePerKg.toStringAsFixed(2)} = ₱${cost.toStringAsFixed(0)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Color(0xFF1A1A1A),
            ),
          ),
        ],
      ),
    );
  }
}
