import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tilapia_manager/models/harvest_record.dart';
import 'package:tilapia_manager/models/pond.dart';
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
  late final PondRepository _pondRepository;
  Pond? _pondData;
  List<HarvestRecord> _harvestHistory = [];
  bool _isLoading = true;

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
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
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

  Future<void> _addHarvest() async {
    final fishCountController = TextEditingController();
    final avgWeightController = TextEditingController();
    final notesController = TextEditingController();
    DateTime selectedDate = DateTime.now();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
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
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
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

        // Update pond fish count
        final currentCount = _pondData?.fishCount ?? 0;
        final newCount = (currentCount - fishCount).clamp(0, double.infinity).toInt();
        await _pondRepository.updateFishCount(
          uid: uid,
          pondId: widget.pondId,
          fishCount: newCount,
        );

        await _loadPondData();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Harvest recorded successfully!'),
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
    final hDate = _pondData?.harvestDate;
    final harvestStr = hDate != null
        ? '${hDate.month}/${hDate.day}/${hDate.year}'
        : 'Not set';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0066CC),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(pondName, style: const TextStyle(fontWeight: FontWeight.w600)),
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
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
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
                    onTap: () => _editDate('stockedDate', 'Stocked Date', sDate),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today, color: Colors.white, size: 20),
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
                          const Icon(Icons.edit, color: Colors.white70, size: 16),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => _editDate('harvestDate', 'Harvest Date', hDate),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.agriculture, color: Colors.white, size: 20),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Harvest: $harvestStr',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const Icon(Icons.edit, color: Colors.white70, size: 16),
                        ],
                      ),
                    ),
                  ),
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
        content: const Text('Are you sure you want to delete this harvest record?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
            ),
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
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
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
                    icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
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
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey[600],
          ),
        ),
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
