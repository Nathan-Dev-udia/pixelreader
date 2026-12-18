import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/library_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/services/firebase_sync_service.dart';

/// Paleta cósmica inspirada em `assets/images/app_logo.png`.
abstract final class _LoginPalette {
  static const Color skyDeep = Color(0xFF040A1C);
  static const Color skyMid = Color(0xFF081633);
  static const Color skyIndigo = Color(0xFF0E1A3D);
  static const Color skyViolet = Color(0xFF151338);
  static const Color cyan = Color(0xFF00D4FF);
  static const Color mint = Color(0xFF2CE6A8);
  static const Color violet = Color(0xFF9B5CFF);
  static const Color starlight = Color(0xFFEAF4FF);
  static const Color mutedText = Color(0xFFC5D6EE);
  static const Color cardFill = Color(0xCC0B1730);
  static const Color cardBorder = Color(0x382CE6A8);
  static const Color subtleText = Color(0xFFB8CAE6);
}

/// Pergunta ao usuário o que fazer com os dados locais ao trocar para uma
/// conta Google diferente da última conta sincronizada no aparelho.
Future<AccountSwitchChoice> showAccountSwitchDialog(
  BuildContext context,
  String accountLabel,
) async {
  if (!context.mounted) return AccountSwitchChoice.cancel;
  final choice = await showDialog<AccountSwitchChoice>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        Icons.manage_accounts_outlined,
        color: Theme.of(dialogContext).colorScheme.primary,
        size: 32,
      ),
      title: const Text('Trocar de conta?'),
      content: Text(
        'Você está entrando como $accountLabel, que é diferente da última conta sincronizada neste aparelho.\n\n'
        'Seus arquivos PDF e EPUB do dispositivo nunca são apagados. Como deseja prosseguir com prateleiras, progresso, citações e lista de desejos?',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(AccountSwitchChoice.cancel),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop(AccountSwitchChoice.mergeWithLocal),
          child: const Text('Mesclar dados'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            dialogContext,
          ).pop(AccountSwitchChoice.replaceLocalWithCloud),
          child: const Text('Usar só esta conta'),
        ),
      ],
    ),
  );
  return choice ?? AccountSwitchChoice.cancel;
}

/// Ícone vetorial oficial de 4 cores do Gmail ("M") para o botão de login.
class GmailLogoIcon extends StatelessWidget {
  const GmailLogoIcon({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GmailLogoPainter(),
      ),
    );
  }
}

class _GmailLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final sx = size.width / 24.0;
    final sy = size.height / 24.0;

    canvas.save();
    canvas.scale(sx, sy);

    // Perna esquerda azul (#4285F4)
    final leftBlue = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    final leftBluePath = Path()
      ..moveTo(2.0, 17.5)
      ..lineTo(2.0, 8.2)
      ..lineTo(6.2, 11.4)
      ..lineTo(6.2, 19.2)
      ..lineTo(3.6, 19.2)
      ..quadraticBezierTo(2.0, 19.2, 2.0, 17.5)
      ..close();
    canvas.drawPath(leftBluePath, leftBlue);

    // Perna direita verde (#34A853)
    final rightGreen = Paint()
      ..color = const Color(0xFF34A853)
      ..style = PaintingStyle.fill;
    final rightGreenPath = Path()
      ..moveTo(22.0, 17.5)
      ..lineTo(22.0, 8.2)
      ..lineTo(17.8, 11.4)
      ..lineTo(17.8, 19.2)
      ..lineTo(20.4, 19.2)
      ..quadraticBezierTo(22.0, 19.2, 22.0, 17.5)
      ..close();
    canvas.drawPath(rightGreenPath, rightGreen);

    // Ombro esquerdo vermelho escuro (#C5221F)
    final leftDarkRed = Paint()
      ..color = const Color(0xFFC5221F)
      ..style = PaintingStyle.fill;
    final leftShoulderPath = Path()
      ..moveTo(2.0, 8.2)
      ..lineTo(2.0, 6.7)
      ..cubicTo(2.0, 4.9, 4.1, 3.9, 5.6, 5.0)
      ..lineTo(6.2, 5.5)
      ..lineTo(6.2, 11.4)
      ..close();
    canvas.drawPath(leftShoulderPath, leftDarkRed);

    // Ombro direito amarelo (#FBBC04)
    final rightYellow = Paint()
      ..color = const Color(0xFFFBBC04)
      ..style = PaintingStyle.fill;
    final rightShoulderPath = Path()
      ..moveTo(22.0, 8.2)
      ..lineTo(22.0, 6.7)
      ..cubicTo(22.0, 4.9, 19.9, 3.9, 18.4, 5.0)
      ..lineTo(17.8, 5.5)
      ..lineTo(17.8, 11.4)
      ..close();
    canvas.drawPath(rightShoulderPath, rightYellow);

    // "V" central vermelho vibrante (#EA4335)
    final centerRed = Paint()
      ..color = const Color(0xFFEA4335)
      ..style = PaintingStyle.fill;
    final centerPath = Path()
      ..moveTo(6.2, 11.4)
      ..lineTo(6.2, 5.5)
      ..lineTo(12.0, 9.85)
      ..lineTo(17.8, 5.5)
      ..lineTo(17.8, 11.4)
      ..lineTo(12.0, 15.75)
      ..close();
    canvas.drawPath(centerPath, centerRed);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Tela inicial opcional para conectar a conta Google (Gmail) e ativar o
/// backup automático na nuvem ou continuar usando apenas localmente.
class CloudLoginScreen extends StatefulWidget {
  const CloudLoginScreen({
    super.key,
    required this.settingsController,
    required this.libraryController,
    this.cloudSync,
  });

  final SettingsController settingsController;
  final LibraryController libraryController;
  final FirebaseSyncService? cloudSync;

  @override
  State<CloudLoginScreen> createState() => _CloudLoginScreenState();
}

class _CloudLoginScreenState extends State<CloudLoginScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientController;
  bool _animationsDisabled = false;

  FirebaseSyncService get _syncService =>
      widget.cloudSync ?? FirebaseSyncService.instance;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations != _animationsDisabled ||
        (!_ambientController.isAnimating && !disableAnimations)) {
      _animationsDisabled = disableAnimations;
      if (disableAnimations) {
        _ambientController.value = 0.25;
        _ambientController.stop();
      } else {
        _ambientController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _ambientController.dispose();
    super.dispose();
  }

  Future<void> _handleSignIn(BuildContext context) async {
    final syncService = _syncService;
    syncService.attachControllers(
      libraryController: widget.libraryController,
      settingsController: widget.settingsController,
    );
    final ok = await syncService.signInWithGoogle(
      onAccountSwitchConfirm: (label) =>
          showAccountSwitchDialog(context, label),
    );
    if (!context.mounted) return;
    if (!ok && syncService.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncService.lastError!)),
      );
    }
  }

  Future<void> _confirmContinueWithoutAccount(BuildContext context) async {
    final action = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.cloud_off_rounded,
          color: Theme.of(dialogContext).colorScheme.error,
          size: 32,
        ),
        title: const Text('Continuar sem conta?'),
        content: const Text(
          'Sem conectar sua conta Google, você perde o backup automático na nuvem:\n\n'
          '• Sua retrospectiva anual e livros lidos não ficam protegidos se você trocar ou formatar o aparelho.\n'
          '• Prateleiras, metadados, progresso, marcadores, citações e lista de desejos ficam salvos apenas neste dispositivo.\n\n'
          'Você pode conectar sua conta Google (Gmail) a qualquer momento na aba Perfil.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Continuar sem conta'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Entrar com Google'),
          ),
        ],
      ),
    );

    if (!context.mounted || action == null) return;
    if (action) {
      await _handleSignIn(context);
    } else {
      await widget.settingsController.setSkippedCloudLogin(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncService = _syncService;
    final theme = Theme.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _LoginPalette.skyDeep,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _ambientController,
                    builder: (context, _) => CustomPaint(
                      painter: _LiteraryFantasyBackdropPainter(
                        progress: _ambientController.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: AnimatedBuilder(
                animation: syncService,
                builder: (context, _) {
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 28,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Center(
                              child: AnimatedBuilder(
                                animation: _ambientController,
                                builder: (context, child) {
                                  final pulse =
                                      0.5 +
                                      0.5 *
                                          math.sin(
                                            _ambientController.value *
                                                math.pi *
                                                4,
                                          );
                                  return Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(24),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: <Color>[
                                          _LoginPalette.cyan,
                                          _LoginPalette.mint,
                                          _LoginPalette.violet,
                                        ],
                                      ),
                                      boxShadow: <BoxShadow>[
                                        BoxShadow(
                                          color: _LoginPalette.cyan.withValues(
                                            alpha: 0.24 + (pulse * 0.22),
                                          ),
                                          blurRadius: 24 + (pulse * 14),
                                          spreadRadius: 1 + (pulse * 2),
                                          offset: const Offset(-6, -2),
                                        ),
                                        BoxShadow(
                                          color: _LoginPalette.violet
                                              .withValues(
                                                alpha: 0.22 + (pulse * 0.20),
                                              ),
                                          blurRadius: 26 + (pulse * 12),
                                          spreadRadius: 1 + (pulse * 2),
                                          offset: const Offset(6, 4),
                                        ),
                                      ],
                                    ),
                                    child: child,
                                  );
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(21),
                                  child: Image.asset(
                                    'assets/images/app_logo.png',
                                    width: 92,
                                    height: 92,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      width: 92,
                                      height: 92,
                                      color: _LoginPalette.skyIndigo,
                                      child: const Icon(
                                        Icons.menu_book_rounded,
                                        size: 44,
                                        color: _LoginPalette.cyan,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Center(
                              child: ShaderMask(
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                      colors: <Color>[
                                        _LoginPalette.starlight,
                                        Color(0xFF7CEBFF),
                                        Color(0xFF6EF2C3),
                                      ],
                                    ).createShader(bounds),
                                blendMode: BlendMode.srcIn,
                                child: Text(
                                  'PixelReader',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(
                                        fontFamily: 'serif',
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.6,
                                        color: _LoginPalette.starlight,
                                      ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Leitura local com backup automático na nuvem para nunca perder sua biblioteca.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: _LoginPalette.mutedText,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Container(
                              decoration: BoxDecoration(
                                color: _LoginPalette.cardFill,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: _LoginPalette.cardBorder,
                                  width: 1,
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    blurRadius: 24,
                                    offset: const Offset(0, 12),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.all(18),
                              child: const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  _BenefitRow(
                                    icon: Icons.cloud_done_outlined,
                                    accentColor: _LoginPalette.cyan,
                                    text:
                                        'Backup automático de metadados e progresso de leitura',
                                  ),
                                  SizedBox(height: 14),
                                  _BenefitRow(
                                    icon: Icons.auto_awesome_outlined,
                                    accentColor: _LoginPalette.mint,
                                    text:
                                        'Retrospectiva anual e livros lidos sempre protegidos',
                                  ),
                                  SizedBox(height: 14),
                                  _BenefitRow(
                                    icon: Icons.bookmarks_outlined,
                                    accentColor: Color(0xFFA78BFA),
                                    text:
                                        'Prateleiras, marcadores, citações e lista de desejos sincronizados',
                                  ),
                                  SizedBox(height: 14),
                                  _BenefitRow(
                                    icon: Icons.smartphone_outlined,
                                    accentColor: Color(0xFF38BDF8),
                                    text:
                                        'Seus arquivos PDF e EPUB continuam apenas no seu aparelho',
                                  ),
                                ],
                              ),
                            ),
                            if (syncService.lastError != null) ...<Widget>[
                              const SizedBox(height: 12),
                              Text(
                                syncService.lastError!,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: const Color(0xFFFF8A8A),
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            FilledButton.icon(
                              onPressed: syncService.isBusy
                                  ? null
                                  : () => _handleSignIn(context),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF111827),
                                disabledBackgroundColor: Colors.white
                                    .withValues(alpha: 0.7),
                                disabledForegroundColor: const Color(
                                  0xFF374151,
                                ),
                                elevation: 6,
                                shadowColor: _LoginPalette.cyan.withValues(
                                  alpha: 0.35,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 15,
                                  horizontal: 20,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                textStyle: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                              icon: syncService.isBusy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Color(0xFF111827),
                                      ),
                                    )
                                  : const GmailLogoIcon(size: 22),
                              label: Text(
                                syncService.isBusy
                                    ? 'Conectando...'
                                    : 'Entrar com Google',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextButton(
                              onPressed: syncService.isBusy
                                  ? null
                                  : () =>
                                        _confirmContinueWithoutAccount(context),
                              style: TextButton.styleFrom(
                                foregroundColor: _LoginPalette.subtleText,
                                disabledForegroundColor: _LoginPalette
                                    .subtleText
                                    .withValues(alpha: 0.45),
                              ),
                              child: const Text('Continuar sem entrar'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({
    required this.icon,
    required this.accentColor,
    required this.text,
  });

  final IconData icon;
  final Color accentColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.14),
            shape: BoxShape.circle,
            border: Border.all(
              color: accentColor.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          child: Icon(icon, size: 18, color: accentColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: const Color(0xFFEAF2FF),
              height: 1.32,
            ),
          ),
        ),
      ],
    );
  }
}

class _StarSeed {
  const _StarSeed({
    required this.x,
    required this.y,
    required this.radius,
    required this.phase,
    required this.speed,
    required this.color,
    required this.isSparkle,
  });

  final double x;
  final double y;
  final double radius;
  final double phase;
  final double speed;
  final Color color;
  final bool isSparkle;
}

class _ShootingStarSeed {
  const _ShootingStarSeed({
    required this.startX,
    required this.startY,
    required this.dx,
    required this.dy,
    required this.offset,
    required this.window,
    required this.tailLength,
    required this.tailStart,
    required this.tailEnd,
  });

  final double startX;
  final double startY;
  final double dx;
  final double dy;
  final double offset;
  final double window;
  final double tailLength;
  final Color tailStart;
  final Color tailEnd;
}

class _PixelSeed {
  const _PixelSeed({
    required this.x,
    required this.baseY,
    required this.size,
    required this.driftX,
    required this.phase,
    required this.color,
  });

  final double x;
  final double baseY;
  final double size;
  final double driftX;
  final double phase;
  final Color color;
}

class _LiteraryFantasyBackdropPainter extends CustomPainter {
  _LiteraryFantasyBackdropPainter({required this.progress});

  final double progress;

  static const List<Color> _starPalette = <Color>[
    _LoginPalette.starlight,
    _LoginPalette.cyan,
    _LoginPalette.mint,
    Color(0xFFC4A7FF),
  ];

  static final List<_StarSeed> _stars = List<_StarSeed>.generate(44, (i) {
    final h1 = ((i * 73 + 17) % 97) / 97.0;
    final h2 = ((i * 41 + 29) % 89) / 89.0;
    final isSparkle = i % 7 == 0;
    return _StarSeed(
      x: 0.04 + h1 * 0.92,
      y: 0.03 + h2 * 0.94,
      radius: isSparkle ? 3.2 + (i % 3) * 1.1 : 0.9 + (i % 3) * 0.55,
      phase: (i * 0.93) % (math.pi * 2),
      speed: (i % 3) + 1.0,
      color: _starPalette[i % _starPalette.length],
      isSparkle: isSparkle,
    );
  });

  static const List<_ShootingStarSeed> _shootingStars = <_ShootingStarSeed>[
    _ShootingStarSeed(
      startX: -0.10,
      startY: 0.08,
      dx: 1.05,
      dy: 0.36,
      offset: 0.04,
      window: 0.16,
      tailLength: 135,
      tailStart: _LoginPalette.cyan,
      tailEnd: _LoginPalette.mint,
    ),
    _ShootingStarSeed(
      startX: 0.12,
      startY: -0.04,
      dx: 0.92,
      dy: 0.44,
      offset: 0.31,
      window: 0.15,
      tailLength: 115,
      tailStart: _LoginPalette.violet,
      tailEnd: _LoginPalette.starlight,
    ),
    _ShootingStarSeed(
      startX: 0.25,
      startY: 0.18,
      dx: 0.88,
      dy: 0.32,
      offset: 0.58,
      window: 0.14,
      tailLength: 120,
      tailStart: _LoginPalette.mint,
      tailEnd: _LoginPalette.cyan,
    ),
    _ShootingStarSeed(
      startX: -0.06,
      startY: 0.46,
      dx: 1.12,
      dy: 0.38,
      offset: 0.80,
      window: 0.15,
      tailLength: 130,
      tailStart: _LoginPalette.violet,
      tailEnd: _LoginPalette.cyan,
    ),
  ];

  static final List<_PixelSeed> _pixels = List<_PixelSeed>.generate(14, (i) {
    final h1 = ((i * 53 + 11) % 83) / 83.0;
    final h2 = ((i * 37 + 19) % 79) / 79.0;
    final color = switch (i % 3) {
      0 => _LoginPalette.cyan,
      1 => _LoginPalette.mint,
      _ => _LoginPalette.violet,
    };
    return _PixelSeed(
      x: 0.06 + h1 * 0.88,
      baseY: h2,
      size: 4.0 + (i % 3) * 2.2,
      driftX: (i.isEven ? 1.0 : -1.0) * (10.0 + (i % 4) * 5.0),
      phase: i / 14.0,
      color: color,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    _paintSkyAndAuroras(canvas, size);
    _paintConstellations(canvas, size);
    _paintLiteraryMotifs(canvas, size);
    _paintStars(canvas, size);
    _paintFloatingPixels(canvas, size);
    _paintShootingStars(canvas, size);
  }

  void _paintSkyAndAuroras(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final skyPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          _LoginPalette.skyDeep,
          _LoginPalette.skyMid,
          _LoginPalette.skyIndigo,
          _LoginPalette.skyViolet,
        ],
        stops: <double>[0.0, 0.36, 0.7, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, skyPaint);

    final sway = math.sin(progress * math.pi * 2);
    final auroras = <(Offset, double, Color)>[
      (
        Offset(size.width * (0.24 + sway * 0.04), size.height * 0.16),
        size.width * 0.58,
        _LoginPalette.cyan.withValues(alpha: 0.14),
      ),
      (
        Offset(size.width * (0.52 - sway * 0.03), size.height * 0.22),
        size.width * 0.52,
        _LoginPalette.mint.withValues(alpha: 0.10),
      ),
      (
        Offset(size.width * (0.80 + sway * 0.03), size.height * 0.30),
        size.width * 0.56,
        _LoginPalette.violet.withValues(alpha: 0.16),
      ),
      (
        Offset(size.width * 0.50, size.height * 0.88),
        size.width * 0.65,
        _LoginPalette.cyan.withValues(alpha: 0.07),
      ),
    ];

    for (final (center, radius, color) in auroras) {
      if (radius <= 0) continue;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            color,
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  void _paintConstellations(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = _LoginPalette.cyan.withValues(alpha: 0.12)
      ..strokeWidth = 0.85
      ..style = PaintingStyle.stroke;

    final topRight = <Offset>[
      Offset(size.width * 0.72, size.height * 0.09),
      Offset(size.width * 0.80, size.height * 0.06),
      Offset(size.width * 0.88, size.height * 0.11),
      Offset(size.width * 0.84, size.height * 0.19),
    ];
    for (var i = 0; i < topRight.length - 1; i++) {
      canvas.drawLine(topRight[i], topRight[i + 1], linePaint);
    }

    final bottomLeft = <Offset>[
      Offset(size.width * 0.09, size.height * 0.76),
      Offset(size.width * 0.17, size.height * 0.80),
      Offset(size.width * 0.14, size.height * 0.89),
      Offset(size.width * 0.25, size.height * 0.86),
    ];
    linePaint.color = _LoginPalette.violet.withValues(alpha: 0.13);
    for (var i = 0; i < bottomLeft.length - 1; i++) {
      canvas.drawLine(bottomLeft[i], bottomLeft[i + 1], linePaint);
    }
  }

  void _paintLiteraryMotifs(Canvas canvas, Size size) {
    final bob1 = math.sin(progress * math.pi * 2) * 8.0;
    final bob2 = math.sin(progress * math.pi * 2 + 2.1) * 10.0;
    final bob3 = math.sin(progress * math.pi * 2 + 4.2) * 7.0;

    // Silhueta sutil de livro aberto no canto superior esquerdo
    _drawOpenBookOutline(
      canvas,
      center: Offset(size.width * 0.14, size.height * 0.14 + bob1),
      bookWidth: 52,
      bookHeight: 30,
      angle: -0.22 + math.sin(progress * math.pi * 2) * 0.04,
      color: _LoginPalette.cyan.withValues(alpha: 0.14),
    );

    // Silhueta sutil de livro aberto no canto inferior direito
    _drawOpenBookOutline(
      canvas,
      center: Offset(size.width * 0.87, size.height * 0.85 + bob2),
      bookWidth: 60,
      bookHeight: 34,
      angle: 0.18 + math.sin(progress * math.pi * 2 + 1.4) * 0.04,
      color: _LoginPalette.violet.withValues(alpha: 0.15),
    );

    // Folhas/páginas flutuantes curvadas nas bordas laterais
    _drawFloatingPage(
      canvas,
      center: Offset(size.width * 0.90, size.height * 0.27 + bob3),
      pageSize: 22,
      angle: 0.35 + math.cos(progress * math.pi * 2) * 0.08,
      color: _LoginPalette.mint.withValues(alpha: 0.14),
    );
    _drawFloatingPage(
      canvas,
      center: Offset(size.width * 0.08, size.height * 0.62 - bob1 * 0.9),
      pageSize: 18,
      angle: -0.42 + math.sin(progress * math.pi * 2 + 1.0) * 0.08,
      color: _LoginPalette.cyan.withValues(alpha: 0.13),
    );
  }

  void _drawOpenBookOutline(
    Canvas canvas, {
    required Offset center,
    required double bookWidth,
    required double bookHeight,
    required double angle,
    required Color color,
  }) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final hw = bookWidth / 2;
    final hh = bookHeight / 2;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    // Página esquerda
    final leftPage = Path()
      ..moveTo(0, -hh * 0.65)
      ..quadraticBezierTo(-hw * 0.5, -hh, -hw, -hh * 0.72)
      ..lineTo(-hw, hh * 0.72)
      ..quadraticBezierTo(-hw * 0.5, hh * 0.5, 0, hh * 0.85)
      ..close();
    canvas.drawPath(leftPage, paint);

    // Página direita
    final rightPage = Path()
      ..moveTo(0, -hh * 0.65)
      ..quadraticBezierTo(hw * 0.5, -hh, hw, -hh * 0.72)
      ..lineTo(hw, hh * 0.72)
      ..quadraticBezierTo(hw * 0.5, hh * 0.5, 0, hh * 0.85)
      ..close();
    canvas.drawPath(rightPage, paint);

    // Linhas sutis de texto nas páginas
    final linePaint = Paint()
      ..color = color.withValues(alpha: color.a * 0.65)
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round;
    for (var i = -1; i <= 1; i++) {
      final y = i * hh * 0.34;
      canvas.drawLine(
        Offset(-hw * 0.78, y),
        Offset(-hw * 0.22, y - 1.5),
        linePaint,
      );
      canvas.drawLine(
        Offset(hw * 0.22, y - 1.5),
        Offset(hw * 0.78, y),
        linePaint,
      );
    }

    canvas.restore();
  }

  void _drawFloatingPage(
    Canvas canvas, {
    required Offset center,
    required double pageSize,
    required double angle,
    required Color color,
  }) {
    final s = pageSize / 2;
    final pagePath = Path()
      ..moveTo(-s * 0.8, -s)
      ..quadraticBezierTo(s * 0.2, -s * 0.65, s * 0.9, -s * 0.85)
      ..quadraticBezierTo(s * 0.55, 0, s * 0.75, s * 0.95)
      ..quadraticBezierTo(-s * 0.1, s * 0.65, -s * 0.95, s * 0.85)
      ..quadraticBezierTo(-s * 0.6, 0, -s * 0.8, -s)
      ..close();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    canvas.drawPath(
      pagePath,
      Paint()
        ..color = color.withValues(alpha: color.a * 0.35)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      pagePath,
      Paint()
        ..color = color
        ..strokeWidth = 1.1
        ..style = PaintingStyle.stroke,
    );
    canvas.restore();
  }

  void _paintStars(Canvas canvas, Size size) {
    for (final star in _stars) {
      final twinkle =
          0.35 +
          0.65 *
              (0.5 +
                  0.5 * math.sin(progress * math.pi * 2 * star.speed + star.phase));
      final pos = Offset(star.x * size.width, star.y * size.height);

      if (star.isSparkle) {
        _drawFourPointSparkle(
          canvas,
          pos,
          star.radius * (0.8 + 0.35 * twinkle),
          star.color.withValues(alpha: 0.28 + 0.62 * twinkle),
        );
      } else {
        final paint = Paint()
          ..color = star.color.withValues(alpha: 0.25 + 0.65 * twinkle);
        canvas.drawCircle(pos, star.radius * (0.85 + 0.25 * twinkle), paint);
      }
    }
  }

  void _drawFourPointSparkle(
    Canvas canvas,
    Offset center,
    double radius,
    Color color,
  ) {
    final inner = radius * 0.24;
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + inner, center.dy - inner)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx + inner, center.dy + inner)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - inner, center.dy + inner)
      ..lineTo(center.dx - radius, center.dy)
      ..lineTo(center.dx - inner, center.dy - inner)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      radius * 0.9,
      Paint()..color = color.withValues(alpha: color.a * 0.22),
    );
  }

  void _paintFloatingPixels(Canvas canvas, Size size) {
    for (final pixel in _pixels) {
      final t = (progress + pixel.phase) % 1.0;
      final y = (1.08 - t * 1.16) * size.height;
      final x =
          pixel.x * size.width +
          math.sin(t * math.pi * 2 + pixel.phase * 6) * pixel.driftX;
      final fade = math.sin(t * math.pi).clamp(0.0, 1.0);
      final alpha = 0.08 + fade * 0.28;
      final rect = Rect.fromCenter(
        center: Offset(x, y),
        width: pixel.size,
        height: pixel.size,
      );
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(1.4));

      canvas.drawRRect(
        rrect.inflate(2.5),
        Paint()..color = pixel.color.withValues(alpha: alpha * 0.28),
      );
      canvas.drawRRect(
        rrect,
        Paint()..color = pixel.color.withValues(alpha: alpha),
      );
    }
  }

  void _paintShootingStars(Canvas canvas, Size size) {
    for (final meteor in _shootingStars) {
      final delta = (progress - meteor.offset + 1.0) % 1.0;
      if (delta > meteor.window) continue;

      final localT = delta / meteor.window;
      final fade = math.sin(localT * math.pi).clamp(0.0, 1.0);

      final head = Offset(
        (meteor.startX + meteor.dx * localT) * size.width,
        (meteor.startY + meteor.dy * localT) * size.height,
      );

      final vectorLen = math.sqrt(
        (meteor.dx * size.width) * (meteor.dx * size.width) +
            (meteor.dy * size.height) * (meteor.dy * size.height),
      );
      if (vectorLen <= 0.001) continue;

      final dirX = (meteor.dx * size.width) / vectorLen;
      final dirY = (meteor.dy * size.height) / vectorLen;
      final tail = Offset(
        head.dx - dirX * meteor.tailLength,
        head.dy - dirY * meteor.tailLength,
      );

      final tailPaint = Paint()
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            meteor.tailStart.withValues(alpha: 0.0),
            meteor.tailEnd.withValues(alpha: 0.45 * fade),
            _LoginPalette.starlight.withValues(alpha: 0.92 * fade),
          ],
          stops: const <double>[0.0, 0.65, 1.0],
        ).createShader(Rect.fromPoints(tail, head));
      canvas.drawLine(tail, head, tailPaint);

      // Halo suave ao redor da cabeça da estrela cadente
      canvas.drawCircle(
        head,
        9.0,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              _LoginPalette.starlight.withValues(alpha: 0.75 * fade),
              meteor.tailEnd.withValues(alpha: 0.25 * fade),
              meteor.tailStart.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: head, radius: 9.0)),
      );
      canvas.drawCircle(
        head,
        2.1,
        Paint()..color = _LoginPalette.starlight.withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiteraryFantasyBackdropPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
