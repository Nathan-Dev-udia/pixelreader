import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'controllers/library_controller.dart';
import 'controllers/settings_controller.dart';
import 'core/services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();

  final settingsService = await SettingsService.create();
  final settingsController = SettingsController(settingsService);
  final libraryController = LibraryController(settings: settingsController);
  await libraryController.initialize();

  runApp(
    PixelReaderApp(
      settingsController: settingsController,
      libraryController: libraryController,
    ),
  );
}
