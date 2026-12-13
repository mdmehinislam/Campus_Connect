import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/services/firebase_service.dart';
import 'core/services/notification_service.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase Core, Analytics & Crashlytics
  try {
    await FirebaseService().initialize();
    await NotificationService().initialize();
  } catch (error) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Campus Connect needs Firebase configuration before it can start.\n\nAdd android/app/google-services.json from your Firebase project, then rebuild.\n\nDetails: $error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ));
    return;
  }

  // Edge to Edge system UI overlay styling
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(const CampusConnectApp());
}
