// Core entry point for the HomeStock application.
// Initializes Firebase and launches the app.
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/config/firebase_options.dart';
import 'app/config/repository_providers.dart';
import 'shared/data/local_store.dart';
import 'shared/data/mock_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = await _openLocalStore();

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

  final container = ProviderContainer(
    overrides: [
      localStoreProvider.overrideWithValue(store),
      if (store != null)
        activeHomeIdProvider.overrideWith((ref) => store.activeHomeId),
    ],
  );
  if (store != null) {
    container.listen(activeHomeIdProvider, (_, id) => store.activeHomeId = id);
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const HomeStockApp(),
    ),
  );
}

/// Loads the records saved on this phone. Without a file system, or if the
/// folder cannot be opened, the app starts empty and keeps nothing.
Future<LocalStore?> _openLocalStore() async {
  if (!kIsWeb) {
    try {
      final folder = await getApplicationSupportDirectory();
      final store = LocalStore(File('${folder.path}/${LocalStore.fileName}'));
      await store.open();
      return store;
    } catch (e) {
      debugPrint('Local storage is not available: $e');
    }
  }
  MockDatabase.instance.clearAllData();
  return null;
}
