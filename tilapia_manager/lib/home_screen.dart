import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tilapia_manager/pond_management_screen.dart';
import 'dart:io';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  final user = FirebaseAuth.instance.currentUser;

  // Sample data - replace with actual Firebase data later
  double avgSize = 15.2;
  double growthRate = 2.3;
  String feedStage = "Grower";
  String stageNumber = "Stage 3";
  double weeklyGrowth = 3.2;
  int fishCount = 0;
  bool _pondsLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPonds();
  }

  Future<void> _loadPonds() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .orderBy('createdAt', descending: false)
          .get();

      int total = 0;
      for (final doc in snapshot.docs) {
        final count = doc.data()['fishCount'] ?? 0;
        total += (count as int);
      }

      if (mounted) {
        setState(() {
          fishCount = total;
          _pondsLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Failed to load ponds: $e');
      if (mounted) setState(() => _pondsLoading = false);
    }
  }

  Future<void> _showPondFeedStages() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final pondsSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .orderBy('name')
          .get();

      // Fetch latest scan for each pond
      final List<Map<String, dynamic>> pondData = [];
      for (final pondDoc in pondsSnapshot.docs) {
        final latestScanSnapshot = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .doc(pondDoc.id)
            .collection('scans')
            .orderBy('scannedAt', descending: true)
            .limit(1)
            .get();

        final pond = pondDoc.data();
        Map<String, dynamic>? latestScan;
        if (latestScanSnapshot.docs.isNotEmpty) {
          latestScan = latestScanSnapshot.docs.first.data();
        }

        pondData.add({
          'name': pond['name'] ?? 'Unnamed Pond',
          'fishCount': pond['fishCount'] ?? 0,
          'latestScan': latestScan,
        });
      }

      if (!mounted) return;
      Navigator.pop(context); // dismiss loading

      if (pondData.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('No ponds found. Please add a pond first.'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        return;
      }

      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          return DraggableScrollableSheet(
            initialChildSize: 0.7,
            minChildSize: 0.4,
            maxChildSize: 0.95,
            builder: (_, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Column(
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
                        'Feed Stage per Pond',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1A1A1A),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: pondData.length,
                        itemBuilder: (context, index) {
                          final pond = pondData[index];
                          final scan = pond['latestScan'] as Map<String, dynamic>?;
                          final stage = scan?['stage'] ?? 'No scan yet';
                          final confidence = scan?['confidence'];
                          final imageUrl = scan?['imageUrl'] as String?;
                          final scannedAt = scan?['scannedAt'] as Timestamp?;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.06),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                              border: Border.all(
                                color: Colors.grey.withOpacity(0.12),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  // Photo or placeholder
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: imageUrl != null && imageUrl.isNotEmpty
                                        ? (imageUrl.startsWith('/')
                                            ? Image.file(
                                                File(imageUrl),
                                                width: 72,
                                                height: 72,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    _buildPhotoPlaceholder(),
                                              )
                                            : Image.network(
                                                imageUrl,
                                                width: 72,
                                                height: 72,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    _buildPhotoPlaceholder(),
                                              ))
                                        : _buildPhotoPlaceholder(),
                                  ),
                                  const SizedBox(width: 14),
                                  // Pond info
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pond['name'],
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF1A1A1A),
                                          ),
                                        ),
                                        if (scannedAt != null)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 2),
                                            child: Text(
                                              'Scanned: ${_formatDate(scannedAt.toDate())}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Colors.grey[400],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  // Feed stage badge
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scan != null
                                          ? const Color(0xFF00B4D8).withOpacity(0.12)
                                          : Colors.grey.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      stage,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: scan != null
                                            ? const Color(0xFF00B4D8)
                                            : Colors.grey,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // dismiss loading
        debugPrint('Error loading pond feed stages: $e');
      }
    }
  }

  Widget _buildPhotoPlaceholder() {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: const Color(0xFFE0F7FA),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.phishing,
        color: Color(0xFF00B4D8),
        size: 32,
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
  }

  void _onNavBarTap(int index) {
    setState(() {
      _selectedIndex = index;
    });
    
    // Navigate based on selection
    switch (index) {
      case 0:
        // Already on Home
        break;
      case 1:
        Navigator.pushNamed(context, '/scan');
        break;
      case 2:
        Navigator.pushNamed(context, '/analytics');
        break;
      case 3:
        Navigator.pushNamed(context, '/profile');
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    String displayName = user?.displayName ?? user?.email?.split('@')[0] ?? 'Farmer';
    
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.topRight,
            colors: [
              Color(0xFF0066CC),
              Color(0xFF00B4D8),
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Header Section
              Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Dashboard',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Welcome back, $displayName!',
                      style: const TextStyle(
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
                      children: [
                        // Scan Your Fish Card
                        Container(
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
                                color: const Color(0xFF0066CC).withOpacity(0.3),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Scan Your Fish',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Use AI to analyze fish size and get feed\nrecommendations',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 20),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(context, '/scan');
                                },
                                icon: const Icon(Icons.camera_alt, size: 22),
                                label: const Text(
                                  'Scan Now',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFF6B35),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 32,
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  elevation: 0,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Stats Grid
                        Row(
                          children: [
                            // Average Size Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.straighten,
                                iconColor: const Color(0xFF0066CC),
                                iconBgColor: const Color(0xFFE3F2FD),
                                value: '$avgSize cm',
                                label: 'Avg. Size',
                                trend: '+$growthRate%',
                                trendPositive: true,
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Feed Stage Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.dining,
                                iconColor: const Color(0xFF00B4D8),
                                iconBgColor: const Color(0xFFE0F7FA),
                                value: feedStage,
                                label: 'Feed Stage',
                                subtitle: stageNumber,
                                trend: null,
                                onTap: () => _showPondFeedStages(),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        Row(
                          children: [
                            // Weekly Growth Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.trending_up,
                                iconColor: const Color(0xFF4CAF50),
                                iconBgColor: const Color(0xFFE8F5E9),
                                value: '$weeklyGrowth%',
                                label: 'Growth Rate',
                                trend: 'Weekly',
                                trendColor: Colors.red,
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Fish Count Card
                            Expanded(
                              child: _buildStatCard(
                                icon: Icons.water,
                                iconColor: const Color(0xFFFF6B35),
                                iconBgColor: const Color(0xFFFFF3E0),
                                value: fishCount.toString(),
                                label: 'Total Fish',
                                trend: null,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const PondManagementScreen(),
                                    ),
                                  ).then((_) => _loadPonds());
                                },
                              ),
                            ),
                          ],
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

  Widget _buildStatCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String value,
    required String label,
    String? subtitle,
    String? trend,
    bool? trendPositive,
    Color? trendColor,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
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
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: iconBgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: 24,
                ),
              ),
              if (trend != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: trendPositive == true
                        ? const Color(0xFFE8F5E9)
                        : trendColor != null
                            ? Colors.red.withOpacity(0.1)
                            : Colors.grey.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      if (trendPositive != null)
                        Icon(
                          trendPositive
                              ? Icons.arrow_upward
                              : Icons.arrow_downward,
                          size: 12,
                          color: trendPositive
                              ? const Color(0xFF4CAF50)
                              : Colors.red,
                        ),
                      const SizedBox(width: 2),
                      Text(
                        trend,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: trendPositive == true
                              ? const Color(0xFF4CAF50)
                              : trendColor ?? Colors.red,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1A1A1A),
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Colors.grey,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.grey,
              ),
            ),
          ],
        ],
      ),
    ),
    );
  }
}