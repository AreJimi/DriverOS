/// Hand-drawn map backdrop used by the ride card and the ride view.
///
/// The real app embeds a Mapbox map; the preview paints a light,
/// deterministic street grid instead so the app has no tile server,
/// no API key, and no network dependency.
library;

import 'package:flutter/material.dart';

/// Paints a stylised city map behind the ride surfaces.
class MapCanvas extends StatelessWidget {
  const MapCanvas({super.key, this.night = false});

  /// Dark variant used behind the dark DriverOS card, if ever needed.
  final bool night;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _MapPainter(night: night), isComplex: false);
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({required this.night});

  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    // Base ground.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = night ? const Color(0xFF10211A) : const Color(0xFFEAF1EC),
    );

    // City blocks: a deterministic staggered grid of soft green cells.
    final blockPaint = Paint()
      ..color = night ? const Color(0xFF1A2E26) : const Color(0xFFF7FAF8);
    final blockPaintAlt = Paint()
      ..color = night ? const Color(0xFF1D342B) : const Color(0xFFEFF6F1);
    const cols = 5;
    const rows = 6;
    final cellW = w / cols;
    final cellH = h / rows;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        // Offset alternate rows to break the grid rhythm.
        final dx = (row.isOdd ? cellW * 0.28 : 0) + col * cellW;
        final rect = Rect.fromLTWH(
          dx + cellW * 0.12,
          row * cellH + cellH * 0.12,
          cellW * 0.62,
          cellH * 0.62,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(7)),
          (row + col) % 3 == 0 ? blockPaintAlt : blockPaint,
        );
      }
    }

    // A river band sweeping across the lower right.
    final river = Path()
      ..moveTo(w * 0.55, h * 1.02)
      ..quadraticBezierTo(w * 0.72, h * 0.72, w * 0.98, h * 0.66)
      ..lineTo(w * 1.04, h * 0.74)
      ..quadraticBezierTo(w * 0.78, h * 0.82, w * 0.68, h * 1.04)
      ..close();
    canvas.drawPath(
      river,
      Paint()
        ..color = night ? const Color(0xFF123041) : const Color(0xFFD8ECF5),
    );

    // Streets: a few smooth arterials plus a fine grid.
    final street = Paint()
      ..color = night ? const Color(0xFF24463A) : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final thin = Paint()
      ..color = night ? const Color(0xFF1F3A30) : const Color(0xFFFDFEFD)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;

    for (var i = 1; i < rows; i++) {
      final y = i * cellH;
      canvas.drawLine(Offset(0, y), Offset(w, y + cellH * 0.06), thin);
    }
    for (var i = 1; i < cols; i++) {
      final x = i * cellW;
      canvas.drawLine(Offset(x, 0), Offset(x + cellW * 0.05, h), thin);
    }

    street.strokeWidth = 7;
    final arterial = Path()
      ..moveTo(-w * 0.05, h * 0.82)
      ..cubicTo(w * 0.22, h * 0.64, w * 0.34, h * 0.52, w * 0.52, h * 0.40)
      ..cubicTo(w * 0.70, h * 0.28, w * 0.80, h * 0.20, w * 1.05, h * 0.12);
    canvas.drawPath(arterial, street);

    street.strokeWidth = 5;
    final cross = Path()
      ..moveTo(w * 0.14, -h * 0.05)
      ..quadraticBezierTo(w * 0.26, h * 0.35, w * 0.20, h * 0.62)
      ..quadraticBezierTo(w * 0.16, h * 0.84, w * 0.30, h * 1.05);
    canvas.drawPath(cross, street);

    // Route dashes from the pickup pin towards the destination pin.
    final routePaint = Paint()
      ..color = const Color(0xFF22A958).withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final route = Path()
      ..moveTo(w * 0.16, h * 0.78)
      ..quadraticBezierTo(w * 0.36, h * 0.58, w * 0.46, h * 0.55)
      ..quadraticBezierTo(w * 0.62, h * 0.50, w * 0.74, h * 0.28);
    _drawDashed(canvas, route, routePaint);

    // Pickup + destination pins.
    _pin(canvas, Offset(w * 0.16, h * 0.78), filled: true);
    _pin(canvas, Offset(w * 0.74, h * 0.28), filled: false);
  }

  void _drawDashed(Canvas canvas, Path path, Paint paint) {
    const dash = 6.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + dash), paint);
        distance += dash + gap;
      }
    }
  }

  void _pin(Canvas canvas, Offset center, {required bool filled}) {
    canvas.drawCircle(
      center,
      7,
      Paint()..color = filled ? const Color(0xFF22A958) : Colors.white,
    );
    canvas.drawCircle(
      center,
      7,
      Paint()
        ..color = const Color(0xFF22A958)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(
      center,
      2.6,
      Paint()..color = filled ? Colors.white : const Color(0xFF22A958),
    );
  }

  @override
  bool shouldRepaint(_MapPainter oldDelegate) => oldDelegate.night != night;
}
