import 'package:flutter/material.dart';

import 'controllers/library_controller.dart';
import 'controllers/settings_controller.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/paper_texture_overlay.dart';
import 'features/home/home_shell.dart';

/// Widget raiz do PixelReader.
class PixelReaderApp extends StatelessWidget {
  const PixelReaderApp({
    super.key,
    required this.settingsController,
    required this.libraryController,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settingsController,
      builder: (context, _) {
        return MaterialApp(
          title: 'PixelReader',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: settingsController.appThemeMode,
          builder: (context, child) {
            if (child == null) return const SizedBox.shrink();
            if (Theme.of(context).brightness == Brightness.light) {
              return PaperTextureOverlay(child: child);
            }
            return child;
          },
          home: HomeShell(
            settingsController: settingsController,
            libraryController: libraryController,
          ),
        );
      },
    );
  }
}
