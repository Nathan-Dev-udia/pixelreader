import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Aplica uma textura sutil de papel envelhecido (grãos, fibras e vinheta suave)
/// sobre o tema claro ("Papel") sem interferir nos toques da interface.
class PaperTextureOverlay extends StatelessWidget {
  const PaperTextureOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        child,
        const Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _VintagePaperPainter(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VintagePaperPainter extends CustomPainter {
  const _VintagePaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Vinheta envelhecida bem sutil nas bordas da folha
    final vignettePaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 1.05,
        colors: <Color>[
          const Color(0x00C8B088),
          const Color(0x0CC8B088),
          const Color(0x1EA68B60),
        ],
        stops: const <double>[0.58, 0.86, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, vignettePaint);

    // Granulação e fibras determinísticas de papel reciclado/envelhecido
    final random = math.Random(1987);
    final speckDark = Paint()
      ..color = const Color(0xFF5A452D).withValues(alpha: 0.032)
      ..style = PaintingStyle.fill;
    final speckLight = Paint()
      ..color = const Color(0xFFFFFDF7).withValues(alpha: 0.045)
      ..style = PaintingStyle.fill;
    final fiberPaint = Paint()
      ..color = const Color(0xFF6B5336).withValues(alpha: 0.028)
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    const tile = 260.0;
    for (double originY = 0; originY < size.height; originY += tile) {
      for (double originX = 0; originX < size.width; originX += tile) {
        final localRand = math.Random(
          1337 + (originX ~/ tile) * 31 + (originY ~/ tile) * 97,
        );
        for (int i = 0; i < 65; i++) {
          final dx = originX + localRand.nextDouble() * tile;
          final dy = originY + localRand.nextDouble() * tile;
          if (dx > size.width || dy > size.height) continue;
          final r = 0.45 + localRand.nextDouble() * 0.9;
          canvas.drawCircle(
            Offset(dx, dy),
            r,
            i.isEven ? speckDark : speckLight,
          );
        }
        for (int i = 0; i < 12; i++) {
          final x1 = originX + localRand.nextDouble() * tile;
          final y1 = originY + localRand.nextDouble() * tile;
          if (x1 > size.width || y1 > size.height) continue;
          final angle = random.nextDouble() * math.pi;
          final length = 6.0 + localRand.nextDouble() * 14.0;
          final x2 = x1 + math.cos(angle) * length;
          final y2 = y1 + math.sin(angle) * length;
          canvas.drawLine(Offset(x1, y1), Offset(x2, y2), fiberPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _VintagePaperPainter oldDelegate) => false;
}
