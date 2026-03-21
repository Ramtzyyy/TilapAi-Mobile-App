import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

bool isLikelyNetworkError(Object error) {
  if (error is SocketException || error is TimeoutException) {
    return true;
  }

  if (error is FirebaseException) {
    const networkCodes = {
      'unavailable',
      'deadline-exceeded',
      'network-request-failed',
      'aborted',
      'cancelled',
    };
    if (networkCodes.contains(error.code.toLowerCase())) {
      return true;
    }
  }

  final lower = error.toString().toLowerCase();
  return lower.contains('unknownhost') ||
      lower.contains('unable to resolve host') ||
      lower.contains('network') ||
      lower.contains('dns') ||
      lower.contains('unavailable');
}

String friendlyFirestoreMessage(
  Object error, {
  String fallback = 'Unable to complete request.',
}) {
  if (isLikelyNetworkError(error)) {
    return 'Network is unstable or offline. Please check your connection and retry.';
  }

  if (error is FirebaseException && error.code.toLowerCase() == 'permission-denied') {
    return 'Permission denied. Please sign in again.';
  }

  return fallback;
}

Future<T> runWithRetry<T>(
  Future<T> Function() operation, {
  int maxAttempts = 3,
  Duration initialDelay = const Duration(milliseconds: 500),
}) async {
  Object? lastError;

  for (int attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      return await operation();
    } catch (error) {
      lastError = error;
      final shouldRetry = isLikelyNetworkError(error) && attempt < maxAttempts;
      if (!shouldRetry) {
        rethrow;
      }

      final multiplier = 1 << (attempt - 1);
      final wait = Duration(milliseconds: initialDelay.inMilliseconds * multiplier);
      await Future.delayed(wait);
    }
  }

  throw lastError ?? Exception('Operation failed after retries.');
}
