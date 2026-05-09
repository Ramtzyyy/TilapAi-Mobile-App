import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:tilapia_manager/models/pond.dart';
import 'package:tilapia_manager/pond_detail_screen.dart';
import 'package:tilapia_manager/services/pond_repository.dart';

class _PondTypeStockingOption {
  final String key;
  final String label;
  final int minFishPerCubicMeter;
  final int maxFishPerCubicMeter;

  const _PondTypeStockingOption({
    required this.key,
    required this.label,
    required this.minFishPerCubicMeter,
    required this.maxFishPerCubicMeter,
  });
}

class PondManagementScreen extends StatefulWidget {
  const PondManagementScreen({super.key});

  @override
  State<PondManagementScreen> createState() => _PondManagementScreenState();
}

class _PondManagementScreenState extends State<PondManagementScreen> {
  static const List<_PondTypeStockingOption> _pondTypeOptions = [
    _PondTypeStockingOption(
      key: 'standard',
      label: 'Standard',
      minFishPerCubicMeter: 5,
      maxFishPerCubicMeter: 6,
    ),
    _PondTypeStockingOption(
      key: 'intensive_beginner',
      label: 'Intensive (Beginner)',
      minFishPerCubicMeter: 15,
      maxFishPerCubicMeter: 30,
    ),
    _PondTypeStockingOption(
      key: 'intensive_pro',
      label: 'Intensive (Pro)',
      minFishPerCubicMeter: 30,
      maxFishPerCubicMeter: 50,
    ),
  ];

  final PondRepository _pondRepository = PondRepository();
  List<Pond> _ponds = [];
  bool _isLoading = true;

  int _recommendedMinFish(double areaSqm, _PondTypeStockingOption pondType) =>
      (areaSqm * pondType.minFishPerCubicMeter).round();
  int _recommendedMaxFish(double areaSqm, _PondTypeStockingOption pondType) =>
      (areaSqm * pondType.maxFishPerCubicMeter).round();

  _PondTypeStockingOption? _pondTypeByKey(String? key) {
    if (key == null) return null;
    for (final option in _pondTypeOptions) {
      if (option.key == key) return option;
    }
    return null;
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
    String? selectedPondTypeKey;

    void updateSuggestedFishCount(StateSetter setDialogState) {
      setDialogState(() {
        areaSqm = _parseArea(areaController.text);
        final selectedType = _pondTypeByKey(selectedPondTypeKey);
        if (selectedType != null &&
            areaSqm != null &&
            areaSqm! > 0 &&
            fishCountController.text.trim().isEmpty) {
          final suggested =
              ((_recommendedMinFish(areaSqm!, selectedType) +
                          _recommendedMaxFish(areaSqm!, selectedType)) /
                      2)
                  .round();
          fishCountController.text = suggested.toString();
        }
      });
    }

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final selectedType = _pondTypeByKey(selectedPondTypeKey);
          return AlertDialog(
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
                const Text('Add New Pond', style: TextStyle(fontSize: 18)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedPondTypeKey,
                    items: _pondTypeOptions
                        .map(
                          (option) => DropdownMenuItem<String>(
                            value: option.key,
                            child: Text(option.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      selectedPondTypeKey = value;
                      updateSuggestedFishCount(setDialogState);
                    },
                    decoration: InputDecoration(
                      labelText: 'Pond Type',
                      hintText: 'Select pond type',
                      prefixIcon: const Icon(Icons.category),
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
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,2}'),
                      ),
                    ],
                    onChanged: (value) {
                      updateSuggestedFishCount(setDialogState);
                    },
                    decoration: InputDecoration(
                      labelText: 'Pond Volume (m³)',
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
                  if (areaSqm != null &&
                      areaSqm! > 0 &&
                      selectedType != null) ...[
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
                        'Recommended stocking: ${_recommendedMinFish(areaSqm!, selectedType)}-${_recommendedMaxFish(areaSqm!, selectedType)} tilapia for ${areaSqm!.toStringAsFixed(1)} m³',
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
                    leading: const Icon(
                      Icons.calendar_today,
                      color: Color(0xFF0066CC),
                    ),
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
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.grey),
                ),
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
                      const SnackBar(
                        content: Text('Please enter a valid pond volume in m³'),
                      ),
                    );
                    return;
                  }
                  final selectedType = _pondTypeByKey(selectedPondTypeKey);
                  if (selectedType == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please select pond type')),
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
          );
        },
      ),
    );

    if (result == true) {
      final selectedType = _pondTypeByKey(selectedPondTypeKey);
      if (selectedType == null) {
        return;
      }
      await _addPond(
        nameController.text.trim(),
        _parseArea(areaController.text) ?? 0,
        int.tryParse(fishCountController.text) ?? 0,
        selectedDate,
        selectedType,
      );
    }
  }

  Future<void> _addPond(
    String name,
    double pondAreaSqm,
    int fishCount,
    DateTime stockedDate,
    _PondTypeStockingOption selectedType,
  ) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      await _pondRepository.addPond(
        uid: uid,
        name: name,
        fishCount: fishCount,
        pondAreaSqm: pondAreaSqm,
        pondType: selectedType.label,
        stockingMinPerCubicMeter: selectedType.minFishPerCubicMeter,
        stockingMaxPerCubicMeter: selectedType.maxFishPerCubicMeter,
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
      MaterialPageRoute(builder: (context) => PondDetailScreen(pondId: pondId)),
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
                  Icon(Icons.water, size: 80, color: Colors.grey[300]),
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
                    style: TextStyle(fontSize: 14, color: Colors.grey[500]),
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
    final hDate = pond.harvestDate;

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
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 12,
        ),
        leading: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFE0F7FA),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.water, color: Color(0xFF00B4D8), size: 28),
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
              'Stocked: $stockedStr',
              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
            ),
            if (hDate != null)
              Text(
                'Harvest: ${hDate.month}/${hDate.day}/${hDate.year}',
                style: TextStyle(fontSize: 12, color: Colors.grey[500]),
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(
                Icons.delete_outline,
                color: Colors.red,
                size: 22,
              ),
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
