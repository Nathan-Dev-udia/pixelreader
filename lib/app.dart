import 'package:flutter/material.dart';

import 'controllers/library_controller.dart';
import 'controllers/settings_controller.dart';
import 'core/services/firebase_sync_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/paper_texture_overlay.dart';
import 'features/auth/cloud_login_screen.dart';
import 'features/home/home_shell.dart';

/// Widget raiz do PixelReader.
class PixelReaderApp extends StatelessWidget {
  const PixelReaderApp({
    super.key,
    required this.settingsController,
    required this.libraryController,
    this.cloudSync,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final FirebaseSyncService? cloudSync;

  @override
  Widget build(BuildContext context) {
    final syncService = cloudSync ?? FirebaseSyncService.instance;
    return AnimatedBuilder(
      animation: settingsController,
      builder: (context, _) {
        final style = settingsController.appThemeStyle;
        final lightTheme =
            style == AppThemeStyle.day ? AppTheme.day() : AppTheme.light();
        return MaterialApp(
          title: 'PixelReader',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: AppTheme.dark(),
          themeMode: settingsController.appThemeMode,
          builder: (context, child) {
            if (child == null) return const SizedBox.shrink();
            final usePaperTexture =
                style != AppThemeStyle.day &&
                Theme.of(context).brightness == Brightness.light;
            if (usePaperTexture) {
              return PaperTextureOverlay(child: child);
            }
            return child;
          },
          home: _AppEntryGate(
            settingsController: settingsController,
            libraryController: libraryController,
            syncService: syncService,
          ),
        );
      },
    );
  }
}

class _AppEntryGate extends StatelessWidget {
  const _AppEntryGate({
    required this.settingsController,
    required this.libraryController,
    required this.syncService,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final FirebaseSyncService syncService;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        settingsController,
        syncService,
      ]),
      builder: (context, _) {
        final showLoginGate =
            syncService.isAvailable &&
            !syncService.isSignedIn &&
            !settingsController.hasSkippedCloudLogin;
        if (showLoginGate) {
          return CloudLoginScreen(
            settingsController: settingsController,
            libraryController: libraryController,
            cloudSync: syncService,
          );
        }
        return HomeShell(
          settingsController: settingsController,
          libraryController: libraryController,
        );
      },
    );
  }
}
