import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'controllers/library_controller.dart';
import 'controllers/settings_controller.dart';
import 'core/services/firebase_sync_service.dart';
import 'core/services/settings_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();

  var firebaseInitialized = Firebase.apps.isNotEmpty;
  if (!firebaseInitialized) {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      firebaseInitialized = true;
    } on FirebaseException catch (error) {
      if (error.code == 'duplicate-app') {
        firebaseInitialized = true;
      } else {
        debugPrint('Falha ao inicializar Firebase: $error');
      }
    } catch (error) {
      debugPrint('Falha ao inicializar Firebase: $error');
    }
  }

  final settingsService = await SettingsService.create();
  final settingsController = SettingsController(settingsService);
  final libraryController = LibraryController(settings: settingsController);

  await FirebaseSyncService.instance.initialize(
    firebaseInitialized: firebaseInitialized,
    libraryController: libraryController,
    settingsController: settingsController,
  );
  await libraryController.initialize();

  runApp(
    PixelReaderApp(
      settingsController: settingsController,
      libraryController: libraryController,
      enableSplash: true,
    ),
  );
}
