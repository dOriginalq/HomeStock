// Core entry point for the HomeStock application.
// Initializes Firebase and launches the app.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';

import 'app/app.dart';
import 'app/config/firebase_options.dart';
import 'shared/data/mock_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Start with a clean slate (no pre-seeded mock rooms, units, or items)
  // so all boundaries, QR units, and positions are captured from real data.
  MockDatabase.instance.clearAllData();

  // Lock to portrait orientation for the initial release.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Enable true edge-to-edge fullscreen layout across modern notched displays.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  const useFirebase = bool.fromEnvironment('USE_FIREBASE', defaultValue: false);
  if (useFirebase) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (e) {
      debugPrint('Firebase initialized in mock/offline mode: $e');
    }
  }

  runApp(
    const ProviderScope(
      child: HomeStockApp(),
    ),
  );
}
