import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tilapia_manager/models/harvest_record.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/services/ai_assistant_service.dart';
import 'package:tilapia_manager/services/pond_repository.dart';

class PondDetailScreen extends StatefulWidget {
  final String pondId;
  final String? testUserId;
  final PondRepository? pondRepository;

  const PondDetailScreen({
    super.key,
    required this.pondId,
    this.testUserId,
    this.pondRepository,
  });

  @override
  State<PondDetailScreen> createState() => _PondDetailScreenState();
}

class _PondDetailScreenState extends State<PondDetailScreen> {
  static const int _defaultMinFishPerCubicMeter = 5;
  static const int _defaultMaxFishPerCubicMeter = 6;

  late final PondRepository _pondRepository;
  AiAssistantService? _aiAssistantService;
  Pond? _pondData;
  Pond? _comparisonPond;
  List<HarvestRecord> _harvestHistory = [];
  bool _isLoading = true;
  bool _isComparing = false;
  String? _compareResultText;
  String? _compareError;
  DateTime? _compareUpdatedAt;
  bool _compareWasCached = false;

  int _recommendedMinFish(double areaSqm) {
    final minFishPerCubicMeter =
        _pondData?.stockingMinPerCubicMeter ?? _defaultMinFishPerCubicMeter;
    return (areaSqm * minFishPerCubicMeter).round();
  }

  int _recommendedMaxFish(double areaSqm) {
    final maxFishPerCubicMeter =
        _pondData?.stockingMaxPerCubicMeter ?? _defaultMaxFishPerCubicMeter;
    return (areaSqm * maxFishPerCubicMeter).round();
  }

  @override
  void initState() {
    super.initState();
    _pondRepository = widget.pondRepository ?? PondRepository();
    _loadPondData();
  }

  Future<void> _loadPondData() async {
    setState(() => _isLoading = true);

    try {
      final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final detailData = await _pondRepository.fetchPondDetailData(
        uid: uid,
        pondId: widget.pondId,
      );

      setState(() {
        _pondData = detailData.pond;
        _harvestHistory = detailData.harvestHistory;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Failed to load pond data: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _updateFishCount() async {
    final controller = TextEditingController(
      text: _pondData?.fishCount.toString() ?? '0',
    );

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Update Fish Count'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: 'Number of Fish',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0066CC),
            ),
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      try {
        final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
        if (uid == null) return;

        await _pondRepository.updateFishCount(
          uid: uid,
          pondId: widget.pondId,
          fishCount: int.parse(result),
        );

        await _loadPondData();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Fish count updated!'),
              backgroundColor: const Color(0xFF4CAF50),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }
      } catch (e) {
        debugPrint('Failed to update fish count: $e');
      }
    }
  }

  Future<void> _editDate(String field, String label, DateTime? current) async {
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (date == null) return;

    try {
      final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      await _pondRepository.updatePondDate(
        uid: uid,
        pondId: widget.pondId,
        field: field,
        date: date,
      );

      await _loadPondData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$label updated!'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to update $field: $e');
    }
  }

  Future<void> _editPondArea() async {
    final currentArea = _pondData?.pondAreaSqm;
    final controller = TextEditingController(
      text: currentArea != null ? currentArea.toStringAsFixed(1) : '',
    );

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Update Pond Volume'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          decoration: InputDecoration(
            labelText: 'Volume (m³)',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0066CC),
            ),
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (result == null || result.trim().isEmpty) return;

    final normalized = result.trim().replaceAll(',', '.');
    final area = double.tryParse(normalized);
    if (area == null || area <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Please enter a valid volume greater than 0.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
      return;
    }

    try {
      final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      await _pondRepository.updatePondArea(
        uid: uid,
        pondId: widget.pondId,
        pondAreaSqm: area,
      );

      await _loadPondData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Pond volume updated!'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to update pond area: $e');
    }
  }

  Future<void> _addHarvest() async {
    final fishCountController = TextEditingController();
    final avgWeightController = TextEditingController();
    final notesController = TextEditingController();
    DateTime selectedDate = DateTime.now();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Record Harvest'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: fishCountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Fish Harvested',
                    prefixIcon: const Icon(Icons.catching_pokemon),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: avgWeightController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Average Weight (kg)',
                    prefixIcon: const Icon(Icons.monitor_weight),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today),
                  title: const Text('Harvest Date'),
                  subtitle: Text(
                    '${selectedDate.month}/${selectedDate.day}/${selectedDate.year}',
                  ),
                  trailing: const Icon(Icons.edit, size: 20),
                  onTap: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: selectedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (date != null) {
                      setDialogState(() {
                        selectedDate = date;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: notesController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Notes (optional)',
                    hintText: 'e.g., market price, buyer info',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0066CC),
              ),
              child: const Text('Save Harvest'),
            ),
          ],
        ),
      ),
    );

    if (result == true) {
      final fishCount = int.tryParse(fishCountController.text) ?? 0;
      final avgWeight = double.tryParse(avgWeightController.text) ?? 0.0;
      final totalWeight = fishCount * avgWeight;
      final harvestRecord = HarvestRecord(
        fishHarvested: fishCount,
        averageWeight: avgWeight,
        totalWeight: totalWeight,
        harvestDate: selectedDate,
        notes: notesController.text.trim(),
      );

      try {
        final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
        if (uid == null) return;

        await _pondRepository.addHarvest(
          uid: uid,
          pondId: widget.pondId,
          harvest: harvestRecord,
        );

        // Business rule: after a harvest event, pond fish count is reset.
        const newCount = 0;
        await _pondRepository.updateFishCount(
          uid: uid,
          pondId: widget.pondId,
          fishCount: newCount,
        );

        await _pondRepository.updatePondDate(
          uid: uid,
          pondId: widget.pondId,
          field: 'harvestDate',
          date: selectedDate,
        );

        await _loadPondData();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'Harvest recorded. Fish count reset to 0. Register new tilapia by updating fish count.',
              ),
              backgroundColor: const Color(0xFF4CAF50),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
        }
      } catch (e) {
        debugPrint('Failed to add harvest: $e');
      }
    }
  }

  String _formatCompareUpdatedAt(DateTime time) {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '${time.month}/${time.day} $hh:$mm';
  }

  Future<Pond?> _pickComparisonPond() async {
    final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return null;
    }

    final ponds = await _pondRepository.fetchPonds(uid: uid);
    final choices = ponds
        .where((pond) => pond.id != widget.pondId)
        .toList(growable: false);

    if (choices.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Add another pond first to compare.'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
      return null;
    }

    return showModalBottomSheet<Pond>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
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
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Choose Pond to Compare',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: choices.length,
                  itemBuilder: (context, index) {
                    final pond = choices[index];
                    final latestStage = pond.latestScan?.stage ?? 'No scan yet';
                    return ListTile(
                      leading: const Icon(
                        Icons.water,
                        color: Color(0xFF0066CC),
                      ),
                      title: Text(pond.name),
                      subtitle: Text('${pond.fishCount} fish • $latestStage'),
                      onTap: () => Navigator.pop(ctx, pond),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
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

  Future<double> _weeklyFeedCostForPond(String uid, String pondId) async {
    final since = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(days: 7)),
    );

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('feedHistory')
          .where('uid', isEqualTo: uid)
          .where('pondId', isEqualTo: pondId)
          .where('date', isGreaterThanOrEqualTo: since)
          .limit(120)
          .get();

      double total = 0;
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final savedTotal = _asDouble(data['total']);
        if (savedTotal > 0) {
          total += savedTotal;
          continue;
        }

        total += _asDouble(data['fryMash']) * _asDouble(data['fryMashPrice']);
        total += _asDouble(data['booster']) * _asDouble(data['boosterPrice']);
        total += _asDouble(data['starter']) * _asDouble(data['starterPrice']);
        total += _asDouble(data['grower']) * _asDouble(data['growerPrice']);
        total += _asDouble(data['finisher']) * _asDouble(data['finisherPrice']);
      }

      return double.parse(total.toStringAsFixed(2));
    } catch (_) {
      return 0;
    }
  }

  Future<double> _averageRecentConfidence(String uid, String pondId) async {
    try {
      final scansSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .collection('scans')
          .orderBy('scannedAt', descending: true)
          .limit(5)
          .get();

      if (scansSnapshot.docs.isEmpty) {
        return 0;
      }

      double sum = 0;
      int count = 0;
      for (final doc in scansSnapshot.docs) {
        final confidence = _asDouble(doc.data()['confidence']);
        if (confidence <= 0) {
          continue;
        }
        sum += confidence;
        count++;
      }

      if (count == 0) {
        return 0;
      }

      return double.parse((sum / count).toStringAsFixed(1));
    } catch (_) {
      return 0;
    }
  }

  Map<String, dynamic> _buildFallbackSummary(Pond pond) {
    final latest = pond.latestScan;
    final daysSince = latest?.scannedAt == null
        ? 3650
        : DateTime.now().difference(latest!.scannedAt!).inDays;

    return {
      'name': pond.name,
      'fishCount': pond.fishCount,
      'latestStage': latest?.stage ?? 'Unknown',
      'daysSinceLastScan': daysSince,
      'averageConfidence': latest?.confidence ?? 0,
      'weeklyFeedCost': 0,
    };
  }

  Future<Map<String, dynamic>> _buildPondSummary(String uid, Pond pond) async {
    final latest = pond.latestScan;
    if (latest == null) {
      return _buildFallbackSummary(pond);
    }

    final daysSince = latest.scannedAt == null
        ? 3650
        : DateTime.now().difference(latest.scannedAt!).inDays;
    final avgConfidence = pond.id == null
        ? latest.confidence
        : await _averageRecentConfidence(uid, pond.id!);
    final weeklyFeedCost = pond.id == null
        ? 0
        : await _weeklyFeedCostForPond(uid, pond.id!);

    return {
      'name': pond.name,
      'fishCount': pond.fishCount,
      'latestStage': latest.stage,
      'daysSinceLastScan': daysSince,
      'averageConfidence': avgConfidence > 0
          ? avgConfidence
          : latest.confidence,
      'weeklyFeedCost': weeklyFeedCost,
    };
  }

  Future<void> _runPondComparison() async {
    final currentPond = _pondData;
    if (currentPond == null) {
      return;
    }

    final selected = await _pickComparisonPond();
    if (selected == null) {
      return;
    }

    final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return;
    }

    setState(() {
      _comparisonPond = selected;
      _isComparing = true;
      _compareError = null;
      _compareWasCached = false;
    });

    try {
      final pondA = await _buildPondSummary(uid, currentPond);
      final pondB = await _buildPondSummary(uid, selected);
      final aiAssistantService = _aiAssistantService ??= AiAssistantService();

      final result = await aiAssistantService.comparePonds(
        pondA: pondA,
        pondB: pondB,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _compareResultText = result.text;
        _compareUpdatedAt = DateTime.now();
        _compareWasCached = result.cached;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _compareError = 'Comparison unavailable right now. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isComparing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFF0066CC),
          foregroundColor: Colors.white,
          title: const Text('Loading...'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final pondName = _pondData?.name ?? 'Pond Details';
    final fishCount = _pondData?.fishCount ?? 0;
    final sDate = _pondData?.stockedDate;
    final stockedStr = sDate != null
        ? '${sDate.month}/${sDate.day}/${sDate.year}'
        : 'Not set';
    final area = _pondData?.pondAreaSqm;
    final areaLabel = area != null
        ? '${area.toStringAsFixed(1)} m³'
        : 'Not set';
    final capacityLabel = area != null
        ? '${_recommendedMinFish(area)}-${_recommendedMaxFish(area)} fish'
        : 'N/A';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0066CC),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          pondName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Pond Info Card
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0066CC), Color(0xFF00B4D8)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Current Fish Count',
                            style: TextStyle(color: Colors.white, fontSize: 14),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$fishCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 40,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        onPressed: _updateFishCount,
                        icon: const Icon(Icons.edit, color: Colors.white),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withOpacity(0.2),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: () =>
                        _editDate('stockedDate', 'Stocked Date', sDate),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.calendar_today,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Stocked: $stockedStr',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.edit,
                            color: Colors.white70,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _editPondArea,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.straighten,
                            color: Colors.white,
                            size: 16,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Volume: $areaLabel | Capacity: $capacityLabel',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.edit,
                            color: Colors.white70,
                            size: 14,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            Container(
              width: double.infinity,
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
                      const Icon(
                        Icons.compare_arrows,
                        color: Color(0xFF0066CC),
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Pond Comparison Assistant',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _comparisonPond == null
                        ? 'Compare this pond against another pond to identify which needs attention first.'
                        : 'Comparing ${_pondData?.name ?? 'Current pond'} vs ${_comparisonPond!.name}',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey[700],
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    onPressed: _isComparing ? null : _runPondComparison,
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(
                      _isComparing
                          ? 'Comparing...'
                          : 'Compare With Another Pond',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0066CC),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _compareResultText ??
                        _compareError ??
                        'AI comparison result will appear here after selecting a second pond.',
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: _compareError == null
                          ? const Color(0xFF334455)
                          : Colors.red[700],
                    ),
                  ),
                  if (_compareUpdatedAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Updated: ${_formatCompareUpdatedAt(_compareUpdatedAt!)}${_compareWasCached ? ' (cached)' : ''}',
                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Harvest History Section
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Harvest History',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1A1A1A),
                  ),
                ),
                TextButton.icon(
                  onPressed: _addHarvest,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('Record Harvest'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_harvestHistory.isEmpty)
              Container(
                padding: const EdgeInsets.all(40),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Center(
                  child: Column(
                    children: [
                      Icon(Icons.water_drop, size: 60, color: Colors.grey[300]),
                      const SizedBox(height: 16),
                      Text(
                        'No harvest recorded yet',
                        style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._harvestHistory.map((harvest) => _buildHarvestCard(harvest)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addHarvest,
        backgroundColor: const Color(0xFF4CAF50),
        icon: const Icon(Icons.agriculture),
        label: const Text('Record Harvest'),
      ),
    );
  }

  Future<void> _deleteHarvest(HarvestRecord harvest) async {
    final harvestId = harvest.id;
    if (harvestId == null || harvestId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Unable to delete: missing harvest id.'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Harvest'),
        content: const Text(
          'Are you sure you want to delete this harvest record?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final uid = widget.testUserId ?? FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      await _pondRepository.deleteHarvest(
        uid: uid,
        pondId: widget.pondId,
        harvestId: harvestId,
      );

      // Restore fish count
      final currentCount = _pondData?.fishCount ?? 0;
      await _pondRepository.updateFishCount(
        uid: uid,
        pondId: widget.pondId,
        fishCount: currentCount + harvest.fishHarvested,
      );

      await _loadPondData();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Harvest record deleted'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to delete harvest: $e');
    }
  }

  Widget _buildHarvestCard(HarvestRecord harvest) {
    final date = harvest.harvestDate;
    final dateStr = date != null
        ? '${date.month}/${date.day}/${date.year}'
        : 'Unknown date';

    // Stocked date from the pond data
    final sDate = _pondData?.stockedDate;
    final stockedDateStr = sDate != null
        ? '${sDate.month}/${sDate.day}/${sDate.year}'
        : 'Not set';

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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.agriculture,
                      color: Color(0xFF4CAF50),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Harvested: $dateStr',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Stocked: $stockedDateStr',
                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    '${harvest.fishHarvested} fish',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF4CAF50),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => _deleteHarvest(harvest),
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                      size: 20,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    tooltip: 'Delete harvest',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildHarvestInfo(
                  'Avg Weight',
                  '${harvest.averageWeight} kg',
                ),
              ),
              Expanded(
                child: _buildHarvestInfo(
                  'Total Weight',
                  '${harvest.totalWeight.toStringAsFixed(1)} kg',
                ),
              ),
            ],
          ),
          if (harvest.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              harvest.notes,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHarvestInfo(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1A1A),
          ),
        ),
      ],
    );
  }
}
