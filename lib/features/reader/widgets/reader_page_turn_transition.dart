import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Aplica transição em 3D simulando uma folha de livro virando para um item
/// dentro de um [PageView] quando [enabled] estiver ativado.
class ReaderPageTurnItem extends StatelessWidget {
  const ReaderPageTurnItem({
    super.key,
    required this.controller,
    required this.index,
    required this.enabled,
    required this.child,
  });

  final PageController controller;
  final int index;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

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
          // Página atual saindo para a esquerda como folha dobrando na lombada.
          final progress = delta.abs().clamp(0.0, 1.0);
          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(-progress * (math.pi * 0.46));

          return Transform(
            alignment: Alignment.centerLeft,
            transform: matrix,
            child: Stack(
              fit: StackFit.passthrough,
              children: <Widget>[
                builtChild!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: progress * 0.16),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: 28,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: <Color>[
                            Colors.transparent,
                            Colors.black.withValues(alpha: progress * 0.28),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Próxima página revelada abaixo da folha que está virando.
        final progress = delta.clamp(0.0, 1.0);
        final scale = 0.965 + 0.035 * (1.0 - progress);
        return Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              builtChild!,
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: progress * 0.08),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                width: 36,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          Colors.black.withValues(alpha: progress * 0.24),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
