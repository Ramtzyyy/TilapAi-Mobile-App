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

  static const Map<String, int> _stageEndDay = {
    'fry': 16,
    'frymash': 16,
    'booster': 46,
    'starter': 79,
    'grower': 114,
    'finisher': 149,
  };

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
    final underperformingPonds = <Map<String, dynamic>>[];

    for (final pond in ponds) {
      final latest = pond.latestScan;
      if (latest == null) {
        continue;
      }

      // Check for stagnant ponds (no scan for 14+ days or never scanned)
      final scannedAt = latest.scannedAt;
      if (scannedAt == null) {
        stagnantPondNames.add(pond.name);
        continue;
      }

      final daysSinceScan = now.difference(scannedAt).inDays;
      if (daysSinceScan >= 14) {
        stagnantPondNames.add(pond.name);
      }

      // Check for underperforming ponds (stage overdue)
      final pondId = pond.id;
      if (pondId != null) {
        final firstScanDate =
            await _loadFirstScanDate(uid, pondId) ?? scannedAt;
        if (firstScanDate != null) {
          final stageKey = _normalizeStageKey(latest.stage);
          final endDay = _stageEndDay[stageKey];
          if (endDay != null) {
            int dayIndex = now.difference(firstScanDate).inDays + 1;
            if (dayIndex < 1) {
              dayIndex = 1;
            }
            if (dayIndex > endDay) {
              final overdueDays = dayIndex - endDay;
              underperformingPonds.add({
                'name': pond.name,
                'stage': latest.stage,
                'expectedDay': endDay,
                'currentDay': dayIndex,
                'overdueDays': overdueDays,
              });
            }
          }
        }
      }

      // Check for starter reminders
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

    // Add underperforming pond alert with detailed info
    if (underperformingPonds.isNotEmpty) {
      underperformingPonds.sort(
        (a, b) =>
            (b['overdueDays'] as int).compareTo(a['overdueDays'] as int),
      );

      final firstThree = underperformingPonds.take(3).toList();
      final detailList = firstThree
          .map((pond) =>
              '${pond['name']} (${pond['stage']}: day ${pond['currentDay']} > expected day ${pond['expectedDay']}, ${pond['overdueDays']} days overdue)')
          .join('; ');

      final hasMore = underperformingPonds.length > 3;
      notifications.add(
        FarmNotificationItem(
          title: 'Underperforming Pond Alert',
          message:
              '${underperformingPonds.length} pond(s) underperforming (stagnant growth): $detailList${hasMore ? '; ...' : ''}.',
          icon: Icons.trending_down_rounded,
          color: const Color(0xFFFF9800),
          priority: 1,
        ),
      );
    }

    if (stagnantPondNames.isNotEmpty) {
      // Build detailed scan alert with days since scan and stage
      final stagnantDetails = <Map<String, dynamic>>[];
      for (final pond in ponds) {
        if (!stagnantPondNames.contains(pond.name)) continue;
        final latest = pond.latestScan;
        if (latest?.scannedAt == null) {
          stagnantDetails.add({
            'name': pond.name,
            'days': 999,
            'stage': latest?.stage ?? 'Unknown',
          });
        } else {
          final days = now.difference(latest!.scannedAt!).inDays;
          if (days >= 14) {
            stagnantDetails.add({
              'name': pond.name,
              'days': days,
              'stage': latest.stage,
            });
          }
        }
      }

      // Sort by days since scan (highest first)
      stagnantDetails.sort(
        (a, b) => (b['days'] as int).compareTo(a['days'] as int),
      );

      final detailList = stagnantDetails
          .take(3)
          .map((detail) {
            final name = detail['name'] as String;
            final days = detail['days'] as int;
            // For ponds with no scan (999 days), show only pond name
            if (days >= 999) {
              return name;
            }
            // For ponds with scan data, show: "PondName (stage): X days no scan"
            final stage = (detail['stage'] as String).isNotEmpty
                ? ' (${detail['stage']})'
                : '';
            final daysText = '$days days no scan';
            return '$name$stage: $daysText';
          })
          .join('; ');

      final hasMore = stagnantDetails.length > 3;
      notifications.add(
        FarmNotificationItem(
          title: 'Scan Stagnant Alert',
          message:
              '${stagnantPondNames.length} pond(s) need new scan (14+ days): $detailList${hasMore ? '; ...' : ''}.',
          icon: Icons.warning_amber_rounded,
          color: const Color(0xFFE53935),
          priority: 0,
        ),
      );
    }

    if (stagnantPondNames.isNotEmpty) {
      // Build detailed scan alert with days since scan and stage
      final stagnantDetails = <Map<String, dynamic>>[];
      for (final pond in ponds) {
        if (!stagnantPondNames.contains(pond.name)) continue;
        final latest = pond.latestScan;
        if (latest?.scannedAt == null) {
          stagnantDetails.add({
            'name': pond.name,
            'days': 999,
            'stage': latest?.stage ?? 'Unknown',
          });
        } else {
          final days = now.difference(latest!.scannedAt!).inDays;
          if (days >= 14) {
            stagnantDetails.add({
              'name': pond.name,
              'days': days,
              'stage': latest.stage,
            });
          }
        }
      }

      // Sort by days since scan (highest first)
      stagnantDetails.sort(
        (a, b) => (b['days'] as int).compareTo(a['days'] as int),
      );

      final detailList = stagnantDetails
          .take(3)
          .map((detail) {
            final name = detail['name'] as String;
            final days = detail['days'] as int;
            // For ponds with no scan (999 days), show only pond name
            if (days >= 999) {
              return name;
            }
            // For ponds with scan data, show: "PondName (stage): X days no scan"
            final stage = (detail['stage'] as String).isNotEmpty
                ? ' (${detail['stage']})'
                : '';
            final daysText = '$days days no scan';
            return '$name$stage: $daysText';
          })
          .join('; ');

      final hasMore = stagnantDetails.length > 3;
      notifications.add(
        FarmNotificationItem(
          title: 'Scan Stagnant Alert',
          message:
              '${stagnantPondNames.length} pond(s) need new scan (14+ days): $detailList${hasMore ? '; ...' : ''}.',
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

  Future<DateTime?> _loadFirstScanDate(String uid, String pondId) async {
    try {
      final scansRef = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ponds')
          .doc(pondId)
          .collection('scans')
          .orderBy('scannedAt', descending: false)
          .limit(1);

      final snapshot = await scansRef.get();
      if (snapshot.docs.isEmpty) {
        return null;
      }

      final data = snapshot.docs.first.data();
      final scannedAt = data['scannedAt'];
      if (scannedAt is Timestamp) {
        return scannedAt.toDate();
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  String _normalizeStageKey(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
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
