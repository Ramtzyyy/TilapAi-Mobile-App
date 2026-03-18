import 'package:tilapia_manager/forgot_password_screen.dart';
import 'package:tilapia_manager/home_screen.dart';
import 'package:tilapia_manager/login_screen.dart';
import 'package:tilapia_manager/scan_screen.dart';
import 'package:tilapia_manager/scan_preview_screen.dart';
import 'package:tilapia_manager/analytics_screen.dart';
import 'package:tilapia_manager/profile_screen.dart';
import 'package:tilapia_manager/signup_screen.dart';
import 'package:tilapia_manager/wrapper_screen.dart';
import 'package:tilapia_manager/account_settings_screen.dart';
import 'package:tilapia_manager/video_preview_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'firebase_options.dart'; // Import the generated file

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Initialize Firebase with the generated options
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform, // Use the generated options
    );
  } catch (e, st) {
    // Print the error so it is visible in the console / DevTools.
    // ignore: avoid_print
    print('Firebase.initializeApp failed: $e');
    // ignore: avoid_print
    print(st);
  }

  // Global error handling so uncaught Flutter errors are visible in the UI
  FlutterError.onError = (FlutterErrorDetails details) {
    // Print to console so they appear in the terminal / DevTools logs
    FlutterError.presentError(details);
    // You can also forward to a logging service here.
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
      final imagePath = ModalRoute.of(context)!.settings.arguments as String;
      return ScanPreviewScreen(imagePath: imagePath);
    },
        '/video-preview': (context) {
          final videoPath = ModalRoute.of(context)!.settings.arguments as String;
          return VideoPreviewScreen(videoPath: videoPath);
        },
        '/analytics': (_) => const AnalyticsScreen(),
        '/profile': (_) => const ProfileScreen(),
        '/account-settings': (_) => const AccountSettingsScreen(),
      },
    );
  }
}