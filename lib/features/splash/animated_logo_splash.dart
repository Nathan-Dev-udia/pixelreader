import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Animação de abertura de 3 segundos inspirada na logo do PixelReader:
/// um livro se abrindo com luz mágica surgindo suavemente atrás dele,
/// pixels luminosos e transição suave para o app.
class AnimatedLogoSplash extends StatefulWidget {
  const AnimatedLogoSplash({
    super.key,
    required this.onFinished,
    this.duration = const Duration(milliseconds: 3000),
  });

  final VoidCallback onFinished;
  final Duration duration;

  @override
  State<AnimatedLogoSplash> createState() => _AnimatedLogoSplashState();
}

class _AnimatedLogoSplashState extends State<AnimatedLogoSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _completed = false;
  bool _started = false;

  static const Color _bgDeep = Color(0xFF040A1C);
  static const Color _bgMid = Color(0xFF091632);
  static const Color _bgViolet = Color(0xFF141236);
  static const Color _cyan = Color(0xFF00D4FF);
  static const Color _mint = Color(0xFF2CE6A8);
  static const Color _violet = Color(0xFF9B5CFF);
  static const Color _starlight = Color(0xFFEAF4FF);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _finish();
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _controller.forward();
    }
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    if (mounted) {
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;

          // Fade-out geral apenas nos últimos 18% (2.46s -> 3.00s)
          final exitOpacity = t < 0.82
              ? 1.0
              : (1.0 - ((t - 0.82) / 0.18)).clamp(0.0, 1.0);

          // Luz central surge suavemente enquanto o livro abre (0.10 -> 0.75)
          final lightProgress = Curves.easeOutCubic.transform(
            ((t - 0.08) / 0.62).clamp(0.0, 1.0),
          );

          // Logo real entra suavemente por cima do livro aberto (0.48 -> 0.74)
          final logoFade = Curves.easeOut.transform(
            ((t - 0.48) / 0.24).clamp(0.0, 1.0),
          );

          // Título "PixelReader" aparece logo após (0.42 -> 0.70)
          final titleProgress = Curves.easeOutCubic.transform(
            ((t - 0.42) / 0.28).clamp(0.0, 1.0),
          );

          return Opacity(
            opacity: exitOpacity,
            child: ColoredBox(
              color: _bgDeep,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CustomPaint(
                    painter: _SplashBackdropPainter(
                      progress: t,
                      lightProgress: lightProgress,
                    ),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 220,
                          height: 170,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              // Livro vetorial se abrindo com aura de luz
                              Opacity(
                                opacity: (1.0 - logoFade * 0.85).clamp(
                                  0.0,
                                  1.0,
                                ),
                                child: CustomPaint(
                                  size: const Size(220, 170),
                                  painter: _OpeningBookPainter(
                                    progress: t,
                                    lightProgress: lightProgress,
                                  ),
                                ),
                              ),
                              // Logo oficial emergindo com glow suave
                              Opacity(
                                opacity: logoFade,
                                child: Transform.scale(
                                  scale: 0.90 + (0.10 * logoFade),
                                  child: Container(
                                    width: 112,
                                    height: 112,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(28),
                                      boxShadow: <BoxShadow>[
                                        BoxShadow(
                                          color: _cyan.withValues(
                                            alpha: 0.34 * lightProgress,
                                          ),
                                          blurRadius: 34,
                                          spreadRadius: 3,
                                        ),
                                        BoxShadow(
                                          color: _violet.withValues(
                                            alpha: 0.28 * lightProgress,
                                          ),
                                          blurRadius: 38,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(28),
                                      child: Image.asset(
                                        'assets/images/app_logo.png',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const SizedBox(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Opacity(
                          opacity: titleProgress,
                          child: Transform.translate(
                            offset: Offset(0, (1.0 - titleProgress) * 14),
                            child: ShaderMask(
                              shaderCallback: (bounds) => const LinearGradient(
                                colors: <Color>[
                                  _starlight,
                                  Color(0xFF7CEBFF),
                                  Color(0xFF6EF2C3),
                                ],
                              ).createShader(bounds),
                              blendMode: BlendMode.srcIn,
                              child: const Text(
                                'PixelReader',
                                style: TextStyle(
                                  fontFamily: 'serif',
                                  fontSize: 30,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                  color: _starlight,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  _SplashBackdropPainter({
    required this.progress,
    required this.lightProgress,
  });

  final double progress;
  final double lightProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height * 0.46);

    // Fundo cósmico
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.1),
          radius: 0.95,
          colors: <Color>[
            _AnimatedLogoSplashState._bgMid,
            _AnimatedLogoSplashState._bgViolet,
            _AnimatedLogoSplashState._bgDeep,
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // Luz surgindo atrás do livro
    final haloRadius = (size.shortestSide * 0.48) * (0.45 + 0.72 * lightProgress);
    if (haloRadius > 0) {
      canvas.drawCircle(
        center,
        haloRadius,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              _AnimatedLogoSplashState._cyan.withValues(
                alpha: 0.30 * lightProgress,
              ),
              _AnimatedLogoSplashState._mint.withValues(
                alpha: 0.16 * lightProgress,
              ),
              _AnimatedLogoSplashState._violet.withValues(
                alpha: 0.14 * lightProgress,
              ),
              Colors.transparent,
            ],
            stops: const <double>[0.0, 0.35, 0.65, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: haloRadius)),
      );
    }

    // Raios suaves de luz irradiando atrás do livro aberto
    if (lightProgress > 0.05) {
      final rayCount = 8;
      for (var i = 0; i < rayCount; i++) {
        final angle = (i / rayCount) * math.pi * 2 + progress * 0.4;
        final outerLen = haloRadius * (0.85 + 0.15 * math.sin(i * 2.1));
        final end = Offset(
          center.dx + math.cos(angle) * outerLen,
          center.dy + math.sin(angle) * outerLen,
        );
        final rayPaint = Paint()
          ..strokeWidth = 2.0 + (i % 2) * 1.4
          ..strokeCap = StrokeCap.round
          ..shader = LinearGradient(
            colors: <Color>[
              _AnimatedLogoSplashState._starlight.withValues(
                alpha: 0.16 * lightProgress,
              ),
              Colors.transparent,
            ],
          ).createShader(Rect.fromPoints(center, end));
        canvas.drawLine(center, end, rayPaint);
      }
    }

    // Pequenos pixels mágicos subindo com o abrir das páginas
    const colors = <Color>[
      _AnimatedLogoSplashState._cyan,
      _AnimatedLogoSplashState._mint,
      _AnimatedLogoSplashState._violet,
    ];
    for (var i = 0; i < 12; i++) {
      final seedAngle = (i / 12) * math.pi * 2;
      final spread = 46.0 + (i % 4) * 24.0;
      final driftT = ((progress - 0.12) / 0.85).clamp(0.0, 1.0);
      final px =
          center.dx +
          math.cos(seedAngle) * spread * (0.65 + 0.65 * driftT) +
          math.sin(progress * math.pi * 2 + i) * 6;
      final py = center.dy + math.sin(seedAngle) * 26 - (driftT * (58 + (i % 3) * 22));
      final fade = math.sin(driftT * math.pi).clamp(0.0, 1.0);
      final pSize = 4.0 + (i % 3) * 2.2;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(px, py), width: pSize, height: pSize),
        const Radius.circular(1.4),
      );
      canvas.drawRRect(
        rrect,
        Paint()..color = colors[i % colors.length].withValues(alpha: fade * 0.72),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SplashBackdropPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.lightProgress != lightProgress;
  }
}

class _OpeningBookPainter extends CustomPainter {
  _OpeningBookPainter({
    required this.progress,
    required this.lightProgress,
  });

  final double progress;
  final double lightProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.56);
    // Abertura das páginas: 0.0 (fechado) -> 1.0 (aberto) entre 0.06 e 0.58
    final openT = Curves.easeOutBack.transform(
      ((progress - 0.06) / 0.52).clamp(0.0, 1.0),
    );
    final open = openT.clamp(0.0, 1.05);

    final pageWidth = 66.0 * (0.14 + 0.86 * open);
    final pageHeight = 76.0;
    final archLift = 16.0 * open;
    final spineY = center.dy + 22;

    final shaderRect = Rect.fromCenter(
      center: center,
      width: 170,
      height: 110,
    );
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: <Color>[
          _AnimatedLogoSplashState._cyan,
          _AnimatedLogoSplashState._mint,
          _AnimatedLogoSplashState._violet,
        ],
      ).createShader(shaderRect);

    // Aura interna saindo da lombada aberta
    final coreGlow = Rect.fromCenter(
      center: Offset(center.dx, spineY - 34),
      width: 110 * (0.2 + 0.8 * lightProgress),
      height: 80 * (0.2 + 0.8 * lightProgress),
    );
    canvas.drawOval(
      coreGlow,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            _AnimatedLogoSplashState._starlight.withValues(
              alpha: 0.35 * lightProgress,
            ),
            _AnimatedLogoSplashState._cyan.withValues(
              alpha: 0.22 * lightProgress,
            ),
            Colors.transparent,
          ],
        ).createShader(coreGlow),
    );

    // Página esquerda
    final leftPage = Path()
      ..moveTo(center.dx, spineY)
      ..quadraticBezierTo(
        center.dx - pageWidth * 0.45,
        spineY - 8,
        center.dx - pageWidth,
        spineY - 6,
      )
      ..lineTo(center.dx - pageWidth, spineY - pageHeight)
      ..quadraticBezierTo(
        center.dx - pageWidth * 0.45,
        spineY - pageHeight - archLift,
        center.dx,
        spineY - pageHeight + 8,
      )
      ..close();

    // Página direita
    final rightPage = Path()
      ..moveTo(center.dx, spineY)
      ..quadraticBezierTo(
        center.dx + pageWidth * 0.45,
        spineY - 8,
        center.dx + pageWidth,
        spineY - 6,
      )
      ..lineTo(center.dx + pageWidth, spineY - pageHeight)
      ..quadraticBezierTo(
        center.dx + pageWidth * 0.45,
        spineY - pageHeight - archLift,
        center.dx,
        spineY - pageHeight + 8,
      )
      ..close();

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(0xFF0A1D3D).withValues(alpha: 0.55);

    canvas.drawPath(leftPage, fillPaint);
    canvas.drawPath(rightPage, fillPaint);
    canvas.drawPath(leftPage, strokePaint);
    canvas.drawPath(rightPage, strokePaint);

    // Lombada central luminosa
    canvas.drawLine(
      Offset(center.dx, spineY - pageHeight + 8),
      Offset(center.dx, spineY),
      Paint()
        ..color = _AnimatedLogoSplashState._mint.withValues(alpha: 0.95)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );

    // Capa externa abrindo atrás das páginas
    final coverWidth = pageWidth + 10 * open;
    final leftCover = Path()
      ..moveTo(center.dx - 10 * open, spineY + 8)
      ..lineTo(center.dx - coverWidth, spineY + 4)
      ..lineTo(center.dx - coverWidth, spineY - pageHeight + 12);
    final rightCover = Path()
      ..moveTo(center.dx + 10 * open, spineY + 8)
      ..lineTo(center.dx + coverWidth, spineY + 4)
      ..lineTo(center.dx + coverWidth, spineY - pageHeight + 12);
    canvas.drawPath(
      leftCover,
      strokePaint..strokeWidth = 2.6,
    );
    canvas.drawPath(
      rightCover,
      strokePaint..strokeWidth = 2.6,
    );
  }

  @override
  bool shouldRepaint(covariant _OpeningBookPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.lightProgress != lightProgress;
  }
}
