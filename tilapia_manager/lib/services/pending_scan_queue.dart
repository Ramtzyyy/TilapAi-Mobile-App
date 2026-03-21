import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tilapia_manager/services/network_resilience.dart';

class PendingScanJob {
  final String pondId;
  final String pondName;
  final String scanType;
  final int queuedAtEpochMs;
  final Map<String, dynamic> scanData;
  final Map<String, dynamic> latestScanData;

  const PendingScanJob({
    required this.pondId,
    required this.pondName,
    required this.scanType,
    required this.queuedAtEpochMs,
    required this.scanData,
    required this.latestScanData,
  });

  DateTime get queuedAt =>
      DateTime.fromMillisecondsSinceEpoch(queuedAtEpochMs);

  Map<String, dynamic> toJson() {
    return {
      'pondId': pondId,
      'pondName': pondName,
      'scanType': scanType,
      'queuedAtEpochMs': queuedAtEpochMs,
      'scanData': scanData,
      'latestScanData': latestScanData,
    };
  }

  factory PendingScanJob.fromJson(Map<String, dynamic> json) {
    final scanData = Map<String, dynamic>.from(json['scanData'] as Map);
    final latestScanData =
        Map<String, dynamic>.from(json['latestScanData'] as Map);

    final pondName = (json['pondName'] as String?) ??
        (scanData['pondName'] as String?) ??
        'Unknown Pond';
    final scanType = (json['scanType'] as String?) ??
        (scanData['scanType'] as String?) ??
        'image';
    final queuedAtEpochMs = (json['queuedAtEpochMs'] as int?) ??
        DateTime.now().millisecondsSinceEpoch;

    return PendingScanJob(
      pondId: json['pondId'] as String,
      pondName: pondName,
      scanType: scanType,
      queuedAtEpochMs: queuedAtEpochMs,
      scanData: scanData,
      latestScanData: latestScanData,
    );
  }
}

class PendingScanQueue {
  static Future<File> _queueFile(String uid) async {
    final appDir = await getApplicationDocumentsDirectory();
    final queueDir = Directory('${appDir.path}/queues');
    if (!await queueDir.exists()) {
      await queueDir.create(recursive: true);
    }
    return File('${queueDir.path}/pending_scans_$uid.json');
  }

  static Future<List<PendingScanJob>> _readQueue(String uid) async {
    final file = await _queueFile(uid);
    if (!await file.exists()) {
      return [];
    }

    try {
      final content = await file.readAsString();
      if (content.trim().isEmpty) {
        return [];
      }

      final decoded = jsonDecode(content);
      if (decoded is! List) {
        return [];
      }

      return decoded
          .map((e) => PendingScanJob.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Failed reading pending scan queue: $e');
      return [];
    }
  }

  static Future<void> _writeQueue(String uid, List<PendingScanJob> jobs) async {
    final file = await _queueFile(uid);
    final content = jsonEncode(jobs.map((e) => e.toJson()).toList());
    await file.writeAsString(content, flush: true);
  }

  static Future<void> enqueue(String uid, PendingScanJob job) async {
    final jobs = await _readQueue(uid);
    jobs.add(job);
    await _writeQueue(uid, jobs);
  }

  static Future<List<PendingScanJob>> listPending(String uid) async {
    return _readQueue(uid);
  }

  static Future<int> pendingCount(String uid) async {
    final jobs = await _readQueue(uid);
    return jobs.length;
  }

  static Future<int> processPending(String uid) async {
    final jobs = await _readQueue(uid);
    if (jobs.isEmpty) {
      return 0;
    }

    final List<PendingScanJob> remaining = [];
    int synced = 0;

    for (final job in jobs) {
      try {
        final pondRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('ponds')
            .doc(job.pondId);

        final scanPayload = {
          ...job.scanData,
          'scannedAt': FieldValue.serverTimestamp(),
        };

        final scanRef = await runWithRetry(
          () => pondRef.collection('scans').add(scanPayload),
        );

        final latestPayload = {
          ...job.latestScanData,
          'scanId': scanRef.id,
          'scannedAt': FieldValue.serverTimestamp(),
        };

        await runWithRetry(
          () => pondRef.set(
            {'latestScan': latestPayload},
            SetOptions(merge: true),
          ),
        );

        synced++;
      } catch (e) {
        if (isLikelyNetworkError(e)) {
          // Keep current and remaining jobs for next sync attempt.
          remaining.add(job);
          remaining.addAll(jobs.skip(jobs.indexOf(job) + 1));
          break;
        }

        // Keep non-network failures as well to avoid data loss.
        remaining.add(job);
      }
    }

    await _writeQueue(uid, remaining);
    return synced;
  }
}
