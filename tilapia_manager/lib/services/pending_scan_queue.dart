import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tilapia_manager/models/latest_scan_summary.dart';
import 'package:tilapia_manager/models/scan_record.dart';
import 'package:tilapia_manager/services/app_logger.dart';
import 'package:tilapia_manager/services/network_resilience.dart';
import 'package:tilapia_manager/services/scan_repository.dart';

class PendingScanJob {
  final String jobId;
  final String pondId;
  final String pondName;
  final String scanType;
  final int queuedAtEpochMs;
  final int retryCount;
  final String? lastError;
  final int? lastTriedAtEpochMs;
  final ScanRecord scanData;
  final LatestScanSummary latestScanData;

  const PendingScanJob({
    required this.jobId,
    required this.pondId,
    required this.pondName,
    required this.scanType,
    required this.queuedAtEpochMs,
    this.retryCount = 0,
    this.lastError,
    this.lastTriedAtEpochMs,
    required this.scanData,
    required this.latestScanData,
  });

  PendingScanJob copyWith({
    String? jobId,
    String? pondId,
    String? pondName,
    String? scanType,
    int? queuedAtEpochMs,
    int? retryCount,
    String? lastError,
    int? lastTriedAtEpochMs,
    ScanRecord? scanData,
    LatestScanSummary? latestScanData,
  }) {
    return PendingScanJob(
      jobId: jobId ?? this.jobId,
      pondId: pondId ?? this.pondId,
      pondName: pondName ?? this.pondName,
      scanType: scanType ?? this.scanType,
      queuedAtEpochMs: queuedAtEpochMs ?? this.queuedAtEpochMs,
      retryCount: retryCount ?? this.retryCount,
      lastError: lastError ?? this.lastError,
      lastTriedAtEpochMs: lastTriedAtEpochMs ?? this.lastTriedAtEpochMs,
      scanData: scanData ?? this.scanData,
      latestScanData: latestScanData ?? this.latestScanData,
    );
  }

  DateTime get queuedAt =>
      DateTime.fromMillisecondsSinceEpoch(queuedAtEpochMs);

  String get dedupeKey {
    return [
      pondId,
      scanType,
      scanData.imageUrl ?? '',
      scanData.stage,
      scanData.stageNumber.toString(),
      queuedAtEpochMs.toString(),
    ].join('|');
  }

  Map<String, dynamic> toJson() {
    return {
      'jobId': jobId,
      'pondId': pondId,
      'pondName': pondName,
      'scanType': scanType,
      'queuedAtEpochMs': queuedAtEpochMs,
      'retryCount': retryCount,
      'lastError': lastError,
      'lastTriedAtEpochMs': lastTriedAtEpochMs,
      'scanData': scanData.toMap(),
      'latestScanData': latestScanData.toMap(),
    };
  }

  factory PendingScanJob.fromJson(Map<String, dynamic> json) {
    final scanData = ScanRecord.fromMap(
      Map<String, dynamic>.from(json['scanData'] as Map),
    );
    final latestScanData = LatestScanSummary.fromMap(
      Map<String, dynamic>.from(json['latestScanData'] as Map),
    );

    final pondName = (json['pondName'] as String?) ??
        scanData.pondName ??
        'Unknown Pond';
    final scanType = (json['scanType'] as String?) ??
        scanData.scanType ??
        'image';
    final queuedAtEpochMs = (json['queuedAtEpochMs'] as int?) ??
        DateTime.now().millisecondsSinceEpoch;
    final retryCount = (json['retryCount'] as int?) ?? 0;
    final lastError = json['lastError'] as String?;
    final lastTriedAtEpochMs = json['lastTriedAtEpochMs'] as int?;

    final jobId = (json['jobId'] as String?) ??
        '${json['pondId'] as String}-$queuedAtEpochMs-$scanType';

    return PendingScanJob(
      jobId: jobId,
      pondId: json['pondId'] as String,
      pondName: pondName,
      scanType: scanType,
      queuedAtEpochMs: queuedAtEpochMs,
      retryCount: retryCount,
      lastError: lastError,
      lastTriedAtEpochMs: lastTriedAtEpochMs,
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
      AppLogger.error(
        'Failed reading pending scan queue; recovering with backup',
        area: 'queue',
        error: e,
        data: {'uid': uid},
      );
      try {
        final backupPath = '${file.path}.corrupt_${DateTime.now().millisecondsSinceEpoch}';
        await file.rename(backupPath);
        AppLogger.warning(
          'Corrupt queue file moved aside',
          area: 'queue',
          data: {'backupPath': backupPath},
        );
      } catch (_) {
        // Best effort only.
      }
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
    if (jobs.any((existing) => existing.dedupeKey == job.dedupeKey)) {
      AppLogger.info(
        'Duplicate pending scan job ignored',
        area: 'queue',
        data: {'uid': uid, 'jobId': job.jobId, 'pondId': job.pondId},
      );
      return;
    }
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

    final scanRepository = ScanRepository();
    final List<PendingScanJob> remaining = List<PendingScanJob>.from(jobs);
    int synced = 0;

    for (int i = 0; i < jobs.length && remaining.isNotEmpty; i++) {
      final job = remaining.first;
      try {
        await scanRepository.saveScanAndLatestWithSummary(
          uid: uid,
          pondId: job.pondId,
          scanRecord: job.scanData,
          latestSummary: job.latestScanData,
        );

        synced++;
        remaining.removeAt(0);
        // Persist checkpoint after each successful replay to reduce duplicate risk.
        await _writeQueue(uid, remaining);
      } catch (e) {
        final updated = job.copyWith(
          retryCount: job.retryCount + 1,
          lastError: e.toString(),
          lastTriedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
        );

        if (isLikelyNetworkError(e)) {
          remaining[0] = updated;
          await _writeQueue(uid, remaining);
          AppLogger.warning(
            'Pending scan replay paused due to network error',
            area: 'queue',
            data: {'uid': uid, 'jobId': job.jobId, 'retryCount': updated.retryCount},
          );
          break;
        }

        // Keep non-network failures and rotate to tail so one bad record does not block all.
        remaining.removeAt(0);
        remaining.add(updated);
        await _writeQueue(uid, remaining);
        AppLogger.error(
          'Pending scan replay failed for one job',
          area: 'queue',
          error: e,
          data: {'uid': uid, 'jobId': job.jobId, 'retryCount': updated.retryCount},
        );
      }
    }

    return synced;
  }
}
