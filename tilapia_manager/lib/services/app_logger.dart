import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

class AppLogger {
  static void info(
    String message, {
    String area = 'app',
    Map<String, dynamic>? data,
  }) {
    _log('INFO', message, area: area, data: data);
  }

  static void warning(
    String message, {
    String area = 'app',
    Map<String, dynamic>? data,
  }) {
    _log('WARN', message, area: area, data: data);
  }

  static void error(
    String message, {
    String area = 'app',
    Object? error,
    StackTrace? stackTrace,
    Map<String, dynamic>? data,
  }) {
    _log(
      'ERROR',
      message,
      area: area,
      error: error,
      stackTrace: stackTrace,
      data: data,
    );
  }

  static void _log(
    String level,
    String message, {
    required String area,
    Object? error,
    StackTrace? stackTrace,
    Map<String, dynamic>? data,
  }) {
    final payload = <String, dynamic>{
      'ts': DateTime.now().toIso8601String(),
      'level': level,
      'area': area,
      'message': message,
      if (data != null && data.isNotEmpty) 'data': data,
      if (error != null) 'error': error.toString(),
    };

    final line = jsonEncode(payload);

    developer.log(
      line,
      name: 'TilapAI',
      error: error,
      stackTrace: stackTrace,
      level: _toLevel(level),
    );

    // Keep debugPrint output for terminal-driven diagnostics in dev mode.
    if (kDebugMode) {
      debugPrint(line);
      if (stackTrace != null) {
        debugPrint(stackTrace.toString());
      }
    }
  }

  static int _toLevel(String level) {
    switch (level) {
      case 'ERROR':
        return 1000;
      case 'WARN':
        return 900;
      default:
        return 800;
    }
  }
}
