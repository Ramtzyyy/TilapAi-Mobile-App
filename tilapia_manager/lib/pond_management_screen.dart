import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/pond_detail_screen.dart';
import 'package:tilapia_manager/services/pond_repository.dart';

class PondManagementScreen extends StatefulWidget {
  const PondManagementScreen({super.key});

  @override
  State<PondManagementScreen> createState() => _PondManagementScreenState();
}

class _PondManagementScreenState extends State<PondManagementScreen> {
  static const int _minFishPerSqm = 3;
  static const int _maxFishPerSqm = 5;

  final PondRepository _pondRepository = PondRepository();
  List<Pond> _ponds = [];
  bool _isLoading = true;

  int _recommendedMinFish(double areaSqm) => (areaSqm * _minFishPerSqm).round();
  int _recommendedMaxFish(double areaSqm) => (areaSqm * _maxFishPerSqm).round();

  bool _isNearHarvest(Pond pond) {
    final scan = pond.latestScan;
    if (scan == null) return false;
    final stage = scan.stage.toLowerCase();
    return scan.stageNumber >= 4 || stage == 'grower' || stage == 'finisher';
  }

  double? _parseArea(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    return double.tryParse(normalized);
  }

  @override
  void initState() {
    super.initState();
    _loadPonds();
  }

  Future<void> _loadPonds() async {
    setState(() => _isLoading = true);

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final ponds = await _pondRepository.fetchPonds(uid: uid);

      setState(() {
        _ponds = ponds;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Failed to load ponds: $e');
      setState(() => _isLoading = false);
    }
  }

  Future<void> _showAddPondDialog() async {
    final nameController = TextEditingController();
    final areaController = TextEditingController();
    final fishCountController = TextEditingController();
    DateTime selectedDate = DateTime.now();
    double? areaSqm;

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F7FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.water,
                  color: Color(0xFF00B4D8),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'Add New Pond',
                style: TextStyle(fontSize: 18),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: 'Pond Name',
                    hintText: 'e.g., Pond 1, East Pond',
                    prefixIcon: const Icon(Icons.label),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF0066CC),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: areaController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  onChanged: (value) {
                    setDialogState(() {
                      areaSqm = _parseArea(value);
                      if (areaSqm != null && areaSqm! > 0 && fishCountController.text.trim().isEmpty) {
                        final suggested = ((_recommendedMinFish(areaSqm!) + _recommendedMaxFish(areaSqm!)) / 2).round();
                        fishCountController.text = suggested.toString();
                      }
                    });
                  },
                  decoration: InputDecoration(
                    labelText: 'Pond Area (sqm)',
                    hintText: 'e.g., 50',
                    prefixIcon: const Icon(Icons.square_foot),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF0066CC),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                if (areaSqm != null && areaSqm! > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFC8E6C9)),
                    ),
                    child: Text(
                      'Recommended stocking: ${_recommendedMinFish(areaSqm!)}-${_recommendedMaxFish(areaSqm!)} tilapia for ${areaSqm!.toStringAsFixed(1)} sqm',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: fishCountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Number of Fish',
                    hintText: '0',
                    prefixIcon: const Icon(Icons.numbers),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF0066CC),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today, color: Color(0xFF0066CC)),
                  title: const Text('Stocked Date'),
                  subtitle: Text(
                    '${selectedDate.month}/${selectedDate.day}/${selectedDate.year}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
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
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              onPressed: () async {
                if (nameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter pond name')),
                  );
                  return;
                }
                final parsedArea = _parseArea(areaController.text);
                if (parsedArea == null || parsedArea <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid pond area in sqm')),
                  );
                  return;
                }
                Navigator.pop(context, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0066CC),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Add Pond'),
            ),
          ],
        ),
      ),
    );

    if (result == true) {
      await _addPond(
        nameController.text.trim(),
        _parseArea(areaController.text) ?? 0,
        int.tryParse(fishCountController.text) ?? 0,
        selectedDate,
      );
    }
  }

  Future<void> _addPond(String name, double pondAreaSqm, int fishCount, DateTime stockedDate) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      await _pondRepository.addPond(
        uid: uid,
        name: name,
        fishCount: fishCount,
        pondAreaSqm: pondAreaSqm,
        stockedDate: stockedDate,
      );

      await _loadPonds();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Pond added successfully!'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to add pond: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Failed to add pond. Try again.'),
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

  Future<void> _deletePond(String pondId, int index) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete Pond'),
        content: const Text(
          'Are you sure you want to delete this pond? All harvest history will be lost.',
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
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

        await _pondRepository.deletePond(uid: uid, pondId: pondId);

      setState(() {
        _ponds.removeAt(index);
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Pond deleted successfully'),
            backgroundColor: const Color(0xFF4CAF50),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to delete pond: $e');
    }
  }

  Future<void> _navigateToPondDetail(String pondId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PondDetailScreen(pondId: pondId),
      ),
    );
    _loadPonds(); // Refresh after returning
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0066CC),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Pond Management',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            onPressed: _showAddPondDialog,
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'Add Pond',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _ponds.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.water,
                        size: 80,
                        color: Colors.grey[300],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No ponds yet',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[600],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Tap + to add your first pond',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[500],
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(20),
                  itemCount: _ponds.length,
                  itemBuilder: (context, index) {
                    final pond = _ponds[index];
                    return _buildPondCard(pond, index);
                  },
                ),
      floatingActionButton: _ponds.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddPondDialog,
              backgroundColor: const Color(0xFF0066CC),
              icon: const Icon(Icons.add),
              label: const Text('Add Pond'),
            ),
    );
  }

  Widget _buildPondCard(Pond pond, int index) {
    final sDate = pond.stockedDate;
    final stockedStr = sDate != null
        ? '${sDate.month}/${sDate.day}/${sDate.year}'
        : 'Not set';
    final area = pond.pondAreaSqm;
    final areaLabel = area != null ? '${area.toStringAsFixed(1)} sqm' : 'Not set';
    final capacityLabel = area != null
      ? '${_recommendedMinFish(area)}-${_recommendedMaxFish(area)} fish'
      : 'N/A';
    final nearHarvest = _isNearHarvest(pond);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        leading: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE0F7FA),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.water,
            color: Color(0xFF00B4D8),
            size: 28,
          ),
        ),
        title: Text(
          pond.name,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A1A),
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              '${pond.fishCount} fish',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              'Area: $areaLabel | Capacity: $capacityLabel',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[500],
              ),
            ),
            Text(
              'Stocked: $stockedStr',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[500],
              ),
            ),
            Text(
              nearHarvest
                  ? 'Harvest status: Near harvest (based on latest stage)'
                  : 'Harvest status: Not near harvest yet',
              style: TextStyle(
                fontSize: 12,
                color: nearHarvest ? const Color(0xFF2E7D32) : Colors.grey[500],
                fontWeight: nearHarvest ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 22),
              onPressed: () => _deletePond(pond.id!, index),
            ),
            const Icon(Icons.chevron_right, color: Colors.grey),
          ],
        ),
        onTap: () => _navigateToPondDetail(pond.id!),
      ),
    );
  }
}
