import 'dart:ui';

import 'package:tilapia_manager/forgot_password_screen.dart';
import 'package:tilapia_manager/home_screen.dart';
import 'package:tilapia_manager/login_screen.dart';
import 'package:tilapia_manager/scan_screen.dart';
import 'package:tilapia_manager/scan_preview_screen.dart';
import 'package:tilapia_manager/analytics_screen.dart';
import 'package:tilapia_manager/profile_screen.dart';
import 'package:tilapia_manager/reports_screen.dart';
import 'package:tilapia_manager/signup_screen.dart';
import 'package:tilapia_manager/wrapper_screen.dart';
import 'package:tilapia_manager/account_settings_screen.dart';
import 'package:tilapia_manager/help_support_screen.dart';
import 'package:tilapia_manager/notifications_screen.dart';
import 'package:tilapia_manager/video_preview_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:tilapia_manager/services/app_logger.dart';
import 'firebase_options.dart'; // Import the generated file

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase with the generated options
  try {
    await Firebase.initializeApp(
      options:
          DefaultFirebaseOptions.currentPlatform, // Use the generated options
    );
  } catch (e, st) {
    AppLogger.error(
      'Firebase.initializeApp failed',
      area: 'bootstrap',
      error: e,
      stackTrace: st,
    );
  }

  // Global error handling so uncaught Flutter errors are visible in the UI
  FlutterError.onError = (FlutterErrorDetails details) {
    // Print to console so they appear in the terminal / DevTools logs
    FlutterError.presentError(details);
    AppLogger.error(
      'Unhandled Flutter framework error',
      area: 'runtime',
      error: details.exception,
      stackTrace: details.stack,
      data: {
        'library': details.library,
        'context': details.context?.toDescription(),
      },
    );
  };

  // Catch uncaught async/platform errors outside FlutterError.onError.
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.error(
      'Unhandled platform error',
      area: 'runtime',
      error: error,
      stackTrace: stack,
    );
    return true;
  };

  // Show a visible error widget instead of a blank white screen when a
  // build-time error occurs.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            'An unexpected error occurred:\n${details.exceptionAsString()}',
            style: const TextStyle(color: Colors.red),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  };

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tilapia Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: false),
      initialRoute: '/',
      routes: {
        '/': (_) => const WrapperScreen(),
        '/home': (_) => const HomeScreen(),
        '/login': (_) => const LoginScreen(),
        '/signup': (_) => const SignUpScreen(),
        '/forgot': (_) => const ForgotPasswordScreen(),
        '/scan': (_) => ScanScreen(), // Added route for ScanPreviewScreen
        '/scan-preview': (context) {
          final args = ModalRoute.of(context)!.settings.arguments;
          if (args is String) {
            return ScanPreviewScreen(imagePath: args);
          }
          if (args is Map) {
            return ScanPreviewScreen(
              imagePath: args['imagePath'] as String,
              isSampling: args['isSampling'] == true,
              samplingPondId: args['samplingPondId'] as String?,
              samplingPondName: args['samplingPondName'] as String?,
              samplingSessionId: args['samplingSessionId'] as String?,
              samplingTargetCount: (args['samplingTargetCount'] as int?) ?? 10,
            );
          }
          throw StateError('scan-preview route arguments are invalid');
        },
        '/video-preview': (context) {
          final videoPath =
              ModalRoute.of(context)!.settings.arguments as String;
          return VideoPreviewScreen(videoPath: videoPath);
        },
        '/analytics': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          final openFeedCostTools =
              args is Map && args['openFeedCostTools'] == true;
          return AnalyticsScreen(openFeedCostTools: openFeedCostTools);
        },
        '/profile': (_) => const ProfileScreen(),
        '/reports': (_) => const ReportsScreen(),
        '/notifications': (_) => const NotificationsScreen(),
        '/account-settings': (_) => const AccountSettingsScreen(),
        '/help-support': (_) => const HelpSupportScreen(),
      },
    );
  }
}
