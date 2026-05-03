import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late Future<MonthlyReportsData> _reportsFuture;
  String _selectedMetric = 'spending'; // 'spending' or 'scans'
  String? _selectedPondId; // null = all ponds
  List<Map<String, String>> _ponds = []; // {id, name}

  @override
  void initState() {
    super.initState();
    _reportsFuture = _loadMonthlyReports();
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
        .map((doc) => {
              'id': doc.id,
              'name': (doc.data()['name'] as String?) ?? 'Unnamed',
            })
        .toList();

    if (mounted) {
      setState(() {
        _ponds = ponds;
      });
    }
  }

  Future<MonthlyReportsData> _loadMonthlyReports() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      throw Exception('User not authenticated');
    }

    // Load feed history (spending data) - filter by pond if selected
    Query feedQuery = FirebaseFirestore.instance
        .collection('feedHistory')
        .where('uid', isEqualTo: uid);

    if (_selectedPondId != null) {
      feedQuery = feedQuery.where('pondId', isEqualTo: _selectedPondId);
    }

    final feedHistorySnapshot = await (feedQuery as Query<Map<String, dynamic>>)
        .orderBy('date', descending: false)
        .get();

    // Load all scans for scan count trends
    final pondsSnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .get();

    // Process feed spending by month
    final monthlySpending = <String, MonthlyFeedSpend>{};
    for (final doc in feedHistorySnapshot.docs) {
      final data = doc.data();
      final recordDate =
          (data['date'] as Timestamp?)?.toDate() ??
          (data['createdAt'] as Timestamp?)?.toDate() ??
          DateTime.now();
      final monthKey =
          '${recordDate.year}-${recordDate.month.toString().padLeft(2, '0')}';

      if (!monthlySpending.containsKey(monthKey)) {
        monthlySpending[monthKey] = MonthlyFeedSpend(
          month: recordDate,
          fryMash: 0,
          booster: 0,
          starter: 0,
          grower: 0,
          finisher: 0,
          total: 0,
        );
      }

      final entry = monthlySpending[monthKey]!;
      final fryMash =
          _asDouble(data['fryMash']) * _asDouble(data['fryMashPrice']);
      final booster =
          _asDouble(data['booster']) * _asDouble(data['boosterPrice']);
      final starter =
          _asDouble(data['starter']) * _asDouble(data['starterPrice']);
      final grower = _asDouble(data['grower']) * _asDouble(data['growerPrice']);
      final finisher =
          _asDouble(data['finisher']) * _asDouble(data['finisherPrice']);

      entry.fryMash += fryMash;
      entry.booster += booster;
      entry.starter += starter;
      entry.grower += grower;
      entry.finisher += finisher;
      entry.total += fryMash + booster + starter + grower + finisher;
    }

    // Process scan counts by month
    final monthlyScanCounts = <String, int>{};
    for (final pondDoc in pondsSnapshot.docs) {
      final scansSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondDoc.id)
          .collection('scans')
          .get();

      for (final scanDoc in scansSnapshot.docs) {
        final data = scanDoc.data();
        final scannedAt =
            (data['scannedAt'] as Timestamp?)?.toDate() ?? DateTime.now();
        final monthKey =
            '${scannedAt.year}-${scannedAt.month.toString().padLeft(2, '0')}';
        monthlyScanCounts[monthKey] = (monthlyScanCounts[monthKey] ?? 0) + 1;
      }
    }

    // Build a fixed 12-month window so older activity is shown consistently.
    final now = DateTime.now();
    final last12Months = <String>[];
    for (int i = 11; i >= 0; i--) {
      final monthDate = DateTime(now.year, now.month - i, 1);
      last12Months.add(
        '${monthDate.year}-${monthDate.month.toString().padLeft(2, '0')}',
      );
    }

    // Prepare chart data
    final spendingData = <BarChartGroupData>[];
    final scanData = <FlSpot>[];

    for (int i = 0; i < last12Months.length; i++) {
      final monthKey = last12Months[i];
      final spending = monthlySpending[monthKey];

      spendingData.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: spending?.total ?? 0,
              color: _getColorForMonth(i),
              width: 8,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(4),
              ),
            ),
          ],
        ),
      );

      final scanCount = monthlyScanCounts[monthKey] ?? 0;
      scanData.add(FlSpot(i.toDouble(), scanCount.toDouble()));
    }

    return MonthlyReportsData(
      monthLabels: last12Months.map(_formatMonthLabel).toList(),
      spendingChartData: spendingData,
      scanChartData: scanData,
      monthlySpendingDetails: monthlySpending,
    );
  }

  String _formatMonthLabel(String monthKey) {
    final parts = monthKey.split('-');
    if (parts.length != 2) return monthKey;
    final month = int.tryParse(parts[1]) ?? 1;
    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    if (month < 1 || month > 12) return monthKey;
    return monthNames[month - 1];
  }

  double _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }

  Color _getColorForMonth(int index) {
    final colors = [
      const Color(0xFF2E86AB),
      const Color(0xFF3A8FB7),
      const Color(0xFF4897C3),
      const Color(0xFF569FCC),
      const Color(0xFF64A7D5),
      const Color(0xFF72AFDE),
      const Color(0xFF80B7E7),
      const Color(0xFF8EBFF0),
      const Color(0xFF9CC7F9),
      const Color(0xFFAAD0FF),
      const Color(0xFFB8D8FF),
      const Color(0xFFC6DFFF),
    ];
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Farm Reports'),
        backgroundColor: const Color(0xFF0066CC),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: FutureBuilder<MonthlyReportsData>(
        future: _reportsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 16),
                  Text('Error: ${snapshot.error}'),
                ],
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(child: Text('No report data available'));
          }

          final data = snapshot.data!;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Metric Selector
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'spending',
                            label: Text('Feed Spending'),
                            icon: Icon(Icons.trending_up),
                          ),
                          ButtonSegment(
                            value: 'scans',
                            label: Text('Scan Activity'),
                            icon: Icon(Icons.camera_alt),
                          ),
                        ],
                        selected: {_selectedMetric},
                        onSelectionChanged: (Set<String> newSelection) {
                          setState(() {
                            _selectedMetric = newSelection.first;
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Feed Spending Chart
                if (_selectedMetric == 'spending') ...[
                  // Pond Selector
                  Container(
                    padding: const EdgeInsets.all(16),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Select Pond',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButton<String?>(
                          value: _selectedPondId,
                          isExpanded: true,
                          hint: const Text('All Ponds'),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('All Ponds'),
                            ),
                            ..._ponds.map((pond) {
                              return DropdownMenuItem<String?>(
                                value: pond['id'],
                                child: Text(pond['name'] ?? 'Unnamed'),
                              );
                            }),
                          ],
                          onChanged: (String? newValue) {
                            setState(() {
                              _selectedPondId = newValue;
                              _reportsFuture = _loadMonthlyReports();
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(16),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Monthly Feed Spending (Last 12 Months)${_selectedPondId != null ? ' - ${_ponds.firstWhere((p) => p["id"] == _selectedPondId, orElse: () => {"name": "Unknown"})["name"]}' : ''}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 300,
                          child: BarChart(
                            BarChartData(
                              alignment: BarChartAlignment.spaceAround,
                              maxY: _getMaxSpending(data.spendingChartData),
                              barGroups: data.spendingChartData,
                              titlesData: FlTitlesData(
                                show: true,
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    interval: 1,
                                    getTitlesWidget: (value, meta) {
                                      if (value % 1 != 0) {
                                        return const SizedBox.shrink();
                                      }
                                      final index = value.toInt();
                                      if (index >= 0 &&
                                          index < data.monthLabels.length) {
                                        return Text(
                                          data.monthLabels[index],
                                          style: const TextStyle(fontSize: 11),
                                        );
                                      }
                                      return const Text('');
                                    },
                                  ),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (value, meta) {
                                      return Text(
                                        '₱${value.toInt()}',
                                        style: const TextStyle(fontSize: 11),
                                      );
                                    },
                                    reservedSize: 50,
                                  ),
                                ),
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: false),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildFeedTypeBreakdown(data),
                ] else ...[
                  // Scan Activity Chart
                  Container(
                    padding: const EdgeInsets.all(16),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Monthly Scan Activity (Last 12 Months)',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1A1A1A),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 300,
                          child: LineChart(
                            LineChartData(
                              minX: 0,
                              maxX: data.monthLabels.isEmpty
                                  ? 0
                                  : (data.monthLabels.length - 1).toDouble(),
                              maxY: _getMaxScans(data.scanChartData),
                              minY: 0,
                              lineBarsData: [
                                LineChartBarData(
                                  spots: data.scanChartData,
                                  isCurved: true,
                                  color: const Color(0xFF0066CC),
                                  barWidth: 3,
                                  dotData: const FlDotData(show: true),
                                  belowBarData: BarAreaData(
                                    show: true,
                                    color: const Color(
                                      0xFF0066CC,
                                    ).withOpacity(0.2),
                                  ),
                                ),
                              ],
                              titlesData: FlTitlesData(
                                show: true,
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    interval: 1,
                                    getTitlesWidget: (value, meta) {
                                      if (value % 1 != 0) {
                                        return const SizedBox.shrink();
                                      }
                                      final index = value.toInt();
                                      if (index >= 0 &&
                                          index < data.monthLabels.length) {
                                        return Text(
                                          data.monthLabels[index],
                                          style: const TextStyle(fontSize: 11),
                                        );
                                      }
                                      return const Text('');
                                    },
                                  ),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    getTitlesWidget: (value, meta) {
                                      return Text(
                                        '${value.toInt()} scans',
                                        style: const TextStyle(fontSize: 11),
                                      );
                                    },
                                    reservedSize: 60,
                                  ),
                                ),
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              gridData: const FlGridData(show: false),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFeedTypeBreakdown(MonthlyReportsData data) {
    // Calculate average monthly breakdown by feed type
    double totalFryMash = 0,
        totalBooster = 0,
        totalStarter = 0,
        totalGrower = 0,
        totalFinisher = 0;
    int count = 0;

    for (final spending in data.monthlySpendingDetails.values) {
      totalFryMash += spending.fryMash;
      totalBooster += spending.booster;
      totalStarter += spending.starter;
      totalGrower += spending.grower;
      totalFinisher += spending.finisher;
      count++;
    }

    if (count == 0) {
      return Container(
        padding: const EdgeInsets.all(16),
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
        child: const Text('No spending data available'),
      );
    }

    final feedTypes = [
      ('Fry Mash', totalFryMash, const Color(0xFF4CAF50)),
      ('Booster', totalBooster, const Color(0xFF00B4D8)),
      ('Starter', totalStarter, const Color(0xFF9C27B0)),
      ('Grower', totalGrower, const Color(0xFFFF9800)),
      ('Finisher', totalFinisher, const Color(0xFFE91E63)),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Average Feed Type Distribution',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1A1A),
            ),
          ),
          const SizedBox(height: 20),
          ...feedTypes.map((type) {
            final percentage = type.$2 > 0
                ? (type.$2 /
                      (totalFryMash +
                          totalBooster +
                          totalStarter +
                          totalGrower +
                          totalFinisher) *
                      100)
                : 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: type.$3,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            type.$1,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '₱${type.$2.toStringAsFixed(2)} (${percentage.toStringAsFixed(1)}%)',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0066CC),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: percentage / 100,
                      minHeight: 6,
                      backgroundColor: type.$3.withOpacity(0.2),
                      valueColor: AlwaysStoppedAnimation<Color>(type.$3),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  double _getMaxSpending(List<BarChartGroupData> data) {
    if (data.isEmpty) return 1000;
    double max = 0;
    for (final group in data) {
      for (final rod in group.barRods) {
        if (rod.toY > max) max = rod.toY;
      }
    }
    return max * 1.1; // Add 10% padding
  }

  double _getMaxScans(List<FlSpot> data) {
    if (data.isEmpty) return 10;
    double max = 0;
    for (final spot in data) {
      if (spot.y > max) max = spot.y;
    }
    return max * 1.2; // Add 20% padding
  }
}

class MonthlyReportsData {
  final List<String> monthLabels;
  final List<BarChartGroupData> spendingChartData;
  final List<FlSpot> scanChartData;
  final Map<String, MonthlyFeedSpend> monthlySpendingDetails;

  MonthlyReportsData({
    required this.monthLabels,
    required this.spendingChartData,
    required this.scanChartData,
    required this.monthlySpendingDetails,
  });
}

class MonthlyFeedSpend {
  final DateTime month;
  double fryMash;
  double booster;
  double starter;
  double grower;
  double finisher;
  double total;

  MonthlyFeedSpend({
    required this.month,
    required this.fryMash,
    required this.booster,
    required this.starter,
    required this.grower,
    required this.finisher,
    required this.total,
  });
}
