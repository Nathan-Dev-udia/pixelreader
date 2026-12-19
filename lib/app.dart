import 'package:flutter/material.dart';

import 'controllers/library_controller.dart';
import 'controllers/settings_controller.dart';
import 'core/services/firebase_sync_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/paper_texture_overlay.dart';
import 'features/auth/cloud_login_screen.dart';
import 'features/home/home_shell.dart';
import 'features/splash/animated_logo_splash.dart';

/// Widget raiz do PixelReader.
class PixelReaderApp extends StatefulWidget {
  const PixelReaderApp({
    super.key,
    required this.settingsController,
    required this.libraryController,
    this.cloudSync,
    this.enableSplash = false,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final FirebaseSyncService? cloudSync;
  final bool enableSplash;

  @override
  State<PixelReaderApp> createState() => _PixelReaderAppState();
}

class _PixelReaderAppState extends State<PixelReaderApp> {
  late bool _showSplash;

  @override
  void initState() {
    super.initState();
    _showSplash = widget.enableSplash;
  }

  @override
  Widget build(BuildContext context) {
    final syncService = widget.cloudSync ?? FirebaseSyncService.instance;
    return AnimatedBuilder(
      animation: widget.settingsController,
      builder: (context, _) {
        final style = widget.settingsController.appThemeStyle;
        final lightTheme =
            style == AppThemeStyle.day ? AppTheme.day() : AppTheme.light();
        return MaterialApp(
          title: 'PixelReader',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: AppTheme.dark(),
          themeMode: widget.settingsController.appThemeMode,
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
          home: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              _AppEntryGate(
                settingsController: widget.settingsController,
                libraryController: widget.libraryController,
                syncService: syncService,
              ),
              if (_showSplash)
                AnimatedLogoSplash(
                  onFinished: () {
                    if (mounted) {
                      setState(() => _showSplash = false);
                    }
                  },
                ),
            ],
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
