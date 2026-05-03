import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:tilapia_manager/models/pond.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Future<List<FarmNotificationItem>> _notificationsFuture;

  @override
  void initState() {
    super.initState();
    _notificationsFuture = _loadNotifications();
  }

  Future<List<FarmNotificationItem>> _loadNotifications() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      return const [];
    }

    final pondsSnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('ponds')
        .orderBy('name')
        .get();

    final ponds = pondsSnapshot.docs
        .map((doc) => Pond.fromMap(doc.data(), id: doc.id))
        .toList(growable: false);

    final now = DateTime.now();
    final notifications = <FarmNotificationItem>[];
    final stagnantPondNames = <String>[];
    final starterReminders = <FarmNotificationItem>[];

    String? underperformingPondName;
    double lowestGrowthScore = double.infinity;

    for (final pond in ponds) {
      final latest = pond.latestScan;
      if (latest == null) {
        continue;
      }

      final baseDate =
          pond.stockedDate ?? pond.createdAt ?? latest.scannedAt ?? now;
      final ageDays = now.difference(baseDate).inDays;
      final safeDays = ageDays <= 0 ? 1 : ageDays;
      final growthScore = latest.size / safeDays;

      if (growthScore < lowestGrowthScore) {
        lowestGrowthScore = growthScore;
        underperformingPondName = pond.name;
      }

      final scannedAt = latest.scannedAt;
      if (scannedAt == null) {
        continue;
      }

      final daysSinceScan = now.difference(scannedAt).inDays;
      if (daysSinceScan >= 14) {
        stagnantPondNames.add(pond.name);
      }

      final stage = latest.stage.toLowerCase().trim();
      final isStarterStage = latest.stageNumber == 3 || stage == 'starter';
      if (isStarterStage && daysSinceScan >= 15) {
        starterReminders.add(
          FarmNotificationItem(
            title: 'Starter Scan Reminder',
            message:
                '${pond.name} is at Starter stage and overdue for scan (${daysSinceScan} days). Scan every 15 days.',
            icon: Icons.camera_alt_outlined,
            color: const Color(0xFF0066CC),
            priority: 2,
          ),
        );
      }
    }

    if (underperformingPondName != null) {
      notifications.add(
        FarmNotificationItem(
          title: 'Underperforming Pond Alert',
          message:
              '$underperformingPondName currently has the lowest growth performance. Check feed amount and pond conditions.',
          icon: Icons.trending_down_rounded,
          color: const Color(0xFFFF9800),
          priority: 1,
        ),
      );
    }

    if (stagnantPondNames.isNotEmpty) {
      final preview = stagnantPondNames.take(3).join(', ');
      final hasMore = stagnantPondNames.length > 3;
      notifications.add(
        FarmNotificationItem(
          title: 'Stage Stagnation Alert',
          message:
              '${stagnantPondNames.length} pond(s) have no recent progress scan for 14+ days: $preview${hasMore ? ', ...' : ''}.',
          icon: Icons.warning_amber_rounded,
          color: const Color(0xFFE53935),
          priority: 0,
        ),
      );
    }

    notifications.addAll(starterReminders);
    notifications.sort((a, b) => a.priority.compareTo(b.priority));
    return notifications;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        backgroundColor: const Color(0xFF0066CC),
      ),
      backgroundColor: const Color(0xFFF5F7FA),
      body: FutureBuilder<List<FarmNotificationItem>>(
        future: _notificationsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const Center(child: Text('Failed to load notifications'));
          }

          final items = snapshot.data ?? const <FarmNotificationItem>[];
          if (items.isEmpty) {
            return const Center(child: Text('No alerts right now.'));
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: item.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(item.icon, color: item.color, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1A1A1A),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.message,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF555555),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class FarmNotificationItem {
  const FarmNotificationItem({
    required this.title,
    required this.message,
    required this.icon,
    required this.color,
    required this.priority,
  });

  final String title;
  final String message;
  final IconData icon;
  final Color color;
  final int priority;
}
