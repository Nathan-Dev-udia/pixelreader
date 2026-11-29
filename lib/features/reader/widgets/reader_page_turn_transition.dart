import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Aplica efeito físico de dobra e desfolhamento de página para um item
/// dentro de um [PageView] quando [enabled] estiver ativado.
class ReaderPageTurnItem extends StatelessWidget {
  const ReaderPageTurnItem({
    super.key,
    required this.controller,
    required this.index,
    required this.enabled,
    required this.child,
    this.pageBackgroundColor,
  });

  final PageController controller;
  final int index;
  final bool enabled;
  final Widget child;
  final Color? pageBackgroundColor;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    final baseBg =
        pageBackgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
    final isDark =
        ThemeData.estimateBrightnessForColor(baseBg) == Brightness.dark;
    final curlHighlight =
        Color.lerp(baseBg, Colors.white, isDark ? 0.16 : 0.65)!;
    final curlMid = Color.lerp(baseBg, Colors.black, isDark ? 0.14 : 0.04)!;
    final curlShade = Color.lerp(baseBg, Colors.black, isDark ? 0.34 : 0.14)!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (width <= 0 || height <= 0) return child;

        return AnimatedBuilder(
          animation: controller,
          child: child,
          builder: (context, builtChild) {
            final currentPage =
                (controller.hasClients && controller.position.haveDimensions)
                    ? (controller.page ?? controller.initialPage.toDouble())
                    : controller.initialPage.toDouble();
            final delta = index - currentPage;

            if (delta.abs() < 0.001 || delta.abs() >= 1.0) {
              return builtChild!;
            }

            if (delta < 0) {
              // Página atual permanece parada enquanto sua borda direita dobra e recolhe.
              final progress = (-delta).clamp(0.0, 1.0);
              final foldX = (1.0 - progress) * width;
              final sinCurve = math.sin(progress * math.pi);
              final curlWidth = math.min(width * 0.24, 92.0) * sinCurve;
              final curlLeft = math.max(0.0, foldX - curlWidth);
              final actualCurlWidth = math.max(0.0, foldX - curlLeft);
              final castWidth = math.min(18.0, curlLeft);

              return Transform.translate(
                offset: Offset(progress * width, 0),
                child: ClipRect(
                  clipper: _PageFoldClipper(
                    Rect.fromLTWH(0, 0, foldX, height),
                  ),
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: <Widget>[
                      builtChild!,
                      if (castWidth > 0.5 && curlWidth > 1.0)
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: curlLeft - castWidth,
                          width: castWidth,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: <Color>[
                                    Colors.transparent,
                                    Colors.black.withValues(
                                      alpha: 0.18 * sinCurve,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (actualCurlWidth > 1.0)
                        Positioned(
                          top: 0,
                          bottom: 0,
                          left: curlLeft,
                          width: actualCurlWidth,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  stops: const <double>[0.0, 0.22, 0.62, 1.0],
                                  colors: <Color>[
                                    curlShade,
                                    curlHighlight,
                                    curlMid,
                                    curlShade,
                                  ],
                                ),
                                border: Border(
                                  left: BorderSide(
                                    color: Colors.black.withValues(
                                      alpha: 0.18 * sinCurve,
                                    ),
                                    width: 0.8,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }

            // Próxima página fica estacionada abaixo e é revelada da direita para a esquerda.
            final progress = delta.clamp(0.0, 1.0);
            final foldX = progress * width;
            final sinCurve = math.sin(progress * math.pi);
            final revealedWidth = math.max(0.0, width - foldX);
            final shadowWidth = math.min(42.0, revealedWidth);

            return Transform.translate(
              offset: Offset(-progress * width, 0),
              child: ClipRect(
                clipper: _PageFoldClipper(
                  Rect.fromLTWH(foldX, 0, revealedWidth, height),
                ),
                child: Stack(
                  fit: StackFit.passthrough,
                  children: <Widget>[
                    builtChild!,
                    if (shadowWidth > 0.5)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: foldX,
                        width: shadowWidth,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: <Color>[
                                  Colors.black.withValues(
                                    alpha: 0.30 * sinCurve,
                                  ),
                                  Colors.black.withValues(
                                    alpha: 0.10 * sinCurve,
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PageFoldClipper extends CustomClipper<Rect> {
  const _PageFoldClipper(this.rect);

  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_PageFoldClipper oldClipper) => oldClipper.rect != rect;
}
