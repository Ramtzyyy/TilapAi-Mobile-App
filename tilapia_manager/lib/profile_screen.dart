import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _selectedIndex = 3; // Profile tab is selected
  final user = FirebaseAuth.instance.currentUser;
  int _alertCount = 0;
  String _alertSummary = 'No alerts';
  String _alertDetails = '';
  bool _alertLoading = false;
  String? _alertSignature;

  static const Map<String, int> _stageEndDay = {
    'fry': 16,
    'frymash': 16,
    'booster': 46,
    'starter': 79,
    'grower': 114,
    'finisher': 149,
  };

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
        Navigator.pushNamed(context, '/analytics');
        break;
      case 3:
        // Already on Profile
        break;
    }
  }

  String _getInitials(String? name, String? email) {
    if (name != null && name.isNotEmpty) {
      final parts = name.split(' ');
      if (parts.length >= 2) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      return name.substring(0, 2).toUpperCase();
    }
    if (email != null && email.isNotEmpty) {
      return email.substring(0, 2).toUpperCase();
    }
    return 'JD';
  }

  Future<void> _logout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Logout',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: const Text('Are you sure you want to logout?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Logout', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );

    if (shouldLogout == true) {
      await FirebaseAuth.instance.signOut();
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
      }
    }
  }

  void _showAlertDetails() {
    if (_alertCount == 0) {
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Alerts',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1A1A1A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _alertSummary,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334455),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _alertDetails.isEmpty ? 'No alerts' : _alertDetails,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey[700],
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  Future<void> _loadAlertInsights(
    String uid,
    List<QueryDocumentSnapshot> pondDocs,
  ) async {
    if (_alertLoading) {
      return;
    }

    final signature = pondDocs.map((doc) {
      final data = doc.data() as Map<String, dynamic>;
      final latest = data['latestScan'] as Map<String, dynamic>?;
      final scannedAt = _asDateTime(latest?['scannedAt']);
      return '${doc.id}:${scannedAt?.millisecondsSinceEpoch ?? 0}';
    }).join('|');

    if (_alertSignature == signature) {
      return;
    }

    _alertSignature = signature;
    _alertLoading = true;

    try {
      final now = DateTime.now();
      final List<String> scanAlerts = [];
      String? underperformingPond;
      int maxOverdueDays = 0;

      for (final doc in pondDocs) {
        final data = doc.data() as Map<String, dynamic>;
        final latest = data['latestScan'] as Map<String, dynamic>?;
        final latestStage = (latest?['stage'] as String?) ?? '';
        final latestScannedAt = _asDateTime(latest?['scannedAt']);

        if (latestScannedAt == null) {
          scanAlerts.add((data['name'] as String?) ?? 'Unnamed Pond');
          continue;
        }

        final lastScanAgeDays = now.difference(latestScannedAt).inDays;
        if (lastScanAgeDays >= 14) {
          scanAlerts.add((data['name'] as String?) ?? 'Unnamed Pond');
        }

        final firstScanDate =
            await _loadFirstScanDate(uid, doc.id) ?? latestScannedAt;
        if (firstScanDate == null) {
          continue;
        }

        final stageKey = _normalizeStageKey(latestStage);
        final endDay = _stageEndDay[stageKey];
        if (endDay == null) {
          continue;
        }

        int dayIndex = now.difference(firstScanDate).inDays + 1;
        if (dayIndex < 1) {
          dayIndex = 1;
        }
        if (dayIndex > endDay) {
          final overdueDays = dayIndex - endDay;
          if (overdueDays > maxOverdueDays) {
            maxOverdueDays = overdueDays;
            underperformingPond = (data['name'] as String?) ?? 'Unnamed Pond';
          }
        }
      }

      final List<String> alertParts = [];
      int alertCount = 0;
      if (underperformingPond != null) {
        alertParts.add('Underperforming: $underperformingPond');
        alertCount += 1;
      }
      if (scanAlerts.isNotEmpty) {
        final display = scanAlerts.take(3).join(', ');
        final suffix = scanAlerts.length > 3
            ? ' +${scanAlerts.length - 3} more'
            : '';
        alertParts.add('Need scan: $display$suffix');
        alertCount += scanAlerts.length;
      }

      if (mounted) {
        setState(() {
          _alertCount = alertCount;
          _alertSummary = alertCount == 0
              ? 'No alerts'
              : '$alertCount alert${alertCount == 1 ? '' : 's'}';
          _alertDetails = alertParts.join('; ');
        });
      }
    } finally {
      _alertLoading = false;
    }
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
      var snapshot = await scansRef.get(
        const GetOptions(source: Source.cache),
      );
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

  String _normalizeStageKey(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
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

  @override
  Widget build(BuildContext context) {
    String displayName = user?.displayName ?? 'John Doe';
    String email = user?.email ?? 'farmer@example.com';
    String initials = _getInitials(user?.displayName, user?.email);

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
                      'Profile',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage your account',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),

              // Main Content Area with real-time updates
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(30),
                      topRight: Radius.circular(30),
                    ),
                  ),
                  child: StreamBuilder<DocumentSnapshot>(
                    stream: user != null
                        ? FirebaseFirestore.instance
                              .collection('users')
                              .doc(user!.uid)
                              .snapshots()
                        : null,
                    builder: (context, farmSnapshot) {
                      // Extract farm data from Firestore
                      String farmName = 'Not Set';
                      String location = 'Not Set';

                      if (farmSnapshot.hasData && farmSnapshot.data!.exists) {
                        final farmData =
                            farmSnapshot.data!.data() as Map<String, dynamic>?;
                        farmName = farmData?['farmName'] ?? 'Not Set';
                        location = farmData?['location'] ?? 'Not Set';
                      }

                      return StreamBuilder<QuerySnapshot>(
                        stream: user != null
                            ? FirebaseFirestore.instance
                                  .collection('users')
                                  .doc(user!.uid)
                                  .collection('ponds')
                                  .snapshots()
                            : null,
                        builder: (context, pondsSnapshot) {
                          // Calculate stats from ponds
                          int totalPonds = 0;
                          int fishCount = 0;

                          if (pondsSnapshot.hasData) {
                            totalPonds = pondsSnapshot.data!.docs.length;
                            for (var doc in pondsSnapshot.data!.docs) {
                              final data = doc.data() as Map<String, dynamic>;
                              fishCount +=
                                  (data['fishCount'] as num?)?.toInt() ?? 0;
                            }
                            if (user != null) {
                              _loadAlertInsights(
                                user!.uid,
                                pondsSnapshot.data!.docs,
                              );
                            }
                          }

                          return SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                // User Info Card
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
                                    children: [
                                      // Avatar and Name
                                      Row(
                                        children: [
                                          Container(
                                            width: 80,
                                            height: 80,
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                                colors: [
                                                  Color(0xFF0066CC),
                                                  Color(0xFF00B4D8),
                                                ],
                                              ),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Center(
                                              child: Text(
                                                initials,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 20),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  displayName,
                                                  style: const TextStyle(
                                                    fontSize: 24,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF1A1A1A),
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  email,
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    color: Colors.grey,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 24),
                                      const Divider(height: 1),
                                      const SizedBox(height: 24),

                                      // Stats Row - Now showing real-time data
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceAround,
                                        children: [
                                          _buildStatItem(
                                            value: totalPonds.toString(),
                                            label: 'Total Ponds',
                                            color: const Color(0xFF0066CC),
                                          ),
                                          Container(
                                            width: 1,
                                            height: 40,
                                            color: Colors.grey[300],
                                          ),
                                          _buildStatItem(
                                            value: fishCount.toString(),
                                            label: 'Total Fish',
                                            color: const Color(0xFF00B4D8),
                                          ),
                                          Container(
                                            width: 1,
                                            height: 40,
                                            color: Colors.grey[300],
                                          ),
                                          _buildStatItem(
                                            value: totalPonds > 0
                                                ? 'Active'
                                                : 'Setup',
                                            label: 'Status',
                                            color: const Color(0xFF4CAF50),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 20),

                                // Farm Information Card - Now showing real-time data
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Farm Information',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1A1A1A),
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      _buildInfoRow('Farm Name', farmName),
                                      const SizedBox(height: 16),
                                      _buildInfoRow('Location', location),
                                      const SizedBox(height: 16),
                                      _buildInfoRow(
                                        'Total Ponds',
                                        '$totalPonds ${totalPonds == 1 ? 'Pond' : 'Ponds'}',
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 20),

                                // Settings Options Card
                                Container(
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
                                    children: [
                                      _buildSettingItem(
                                        icon: Icons.settings_outlined,
                                        iconColor: const Color(0xFF0066CC),
                                        iconBgColor: const Color(0xFFE3F2FD),
                                        title: 'Account Settings',
                                        onTap: () {
                                          Navigator.pushNamed(
                                            context,
                                            '/account-settings',
                                          );
                                        },
                                      ),
                                      if (_alertCount > 0) ...[
                                        const Divider(height: 1, indent: 76),
                                        _buildSettingItem(
                                          icon: Icons.notifications_outlined,
                                          iconColor: const Color(0xFF00B4D8),
                                          iconBgColor: const Color(0xFFE0F7FA),
                                          title: 'Notifications',
                                          trailing: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF00B4D8),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              _alertCount.toString(),
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          onTap: _showAlertDetails,
                                        ),
                                      ],
                                      const Divider(height: 1, indent: 76),
                                      _buildSettingItem(
                                        icon: Icons.description_outlined,
                                        iconColor: const Color(0xFF9C27B0),
                                        iconBgColor: const Color(0xFFF3E5F5),
                                        title: 'Reports',
                                        onTap: () {
                                          Navigator.pushNamed(
                                            context,
                                            '/reports',
                                          );
                                        },
                                      ),
                                      const Divider(height: 1, indent: 76),
                                      _buildSettingItem(
                                        icon: Icons.help_outline,
                                        iconColor: const Color(0xFF4CAF50),
                                        iconBgColor: const Color(0xFFE8F5E9),
                                        title: 'Help & Support',
                                        onTap: () {
                                          Navigator.pushNamed(
                                            context,
                                            '/help-support',
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 20),

                                // Logout Button
                                SizedBox(
                                  width: double.infinity,
                                  height: 56,
                                  child: OutlinedButton.icon(
                                    onPressed: _logout,
                                    icon: const Icon(Icons.logout, size: 20),
                                    label: const Text(
                                      'Logout',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.red,
                                      side: const BorderSide(
                                        color: Colors.red,
                                        width: 2,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 20),
                              ],
                            ),
                          );
                        },
                      );
                    },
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

  Widget _buildStatItem({
    required String value,
    required String label,
    required Color color,
  }) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: color,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            color: Colors.grey,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 15,
            color: Colors.grey,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0066CC),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingItem({
    required IconData icon,
    required Color iconColor,
    required Color iconBgColor,
    required String title,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconBgColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A1A),
                ),
              ),
            ),
            if (trailing != null) ...[
              trailing,
              const SizedBox(width: 8),
            ],
            const Icon(Icons.chevron_right, color: Colors.grey, size: 24),
          ],
        ),
      ),
    );
  }
}
