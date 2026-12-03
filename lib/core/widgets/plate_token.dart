import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models/milestone_token.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Flat Paper & Ink vector artwork for a Calibrated Foundry Plate milestone
/// token.
class PlateTokenGraphic extends StatelessWidget {
  final MilestoneTokenSpec spec;
  final double size;
  final bool unlocked;
  final bool useChampagneAccent;
  final bool showLabel;

  const PlateTokenGraphic({
    super.key,
    required this.spec,
    this.size = 56,
    this.unlocked = true,
    this.useChampagneAccent = false,
    this.showLabel = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        size: Size.square(size),
        painter: PlateTokenPainter(
          colors: context.colors,
          spec: spec,
          unlocked: unlocked,
          useChampagneAccent: useChampagneAccent,
          showLabel: showLabel,
        ),
      ),
    );
  }
}

/// CustomPainter for a Calibrated Foundry Plate token.
///
/// Exposed publicly so offscreen renderers (such as [TokenCardRenderer]) can
/// paint the exact same vector plate directly onto a `dart:ui` [Canvas].
class PlateTokenPainter extends CustomPainter {
  final AppColors colors;
  final MilestoneTokenSpec spec;
  final bool unlocked;
  final bool useChampagneAccent;
  final bool showLabel;

  const PlateTokenPainter({
    required this.colors,
    required this.spec,
    this.unlocked = true,
    this.useChampagneAccent = false,
    this.showLabel = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = side / 2;

    if (!unlocked) {
      _paintLocked(canvas, center, radius, side);
      return;
    }

    _paintUnlocked(canvas, center, radius, side);
  }

  void _paintUnlocked(Canvas canvas, Offset center, double radius, double side) {
    final fillColor = useChampagneAccent
        ? colors.tertiaryContainer
        : colors.surface;
    final inkColor = useChampagneAccent ? colors.tertiary : colors.primary;
    final subtleColor = useChampagneAccent
        ? colors.tertiary.withValues(alpha: 0.42)
        : colors.border;
    final labelColor = useChampagneAccent
        ? colors.tertiary
        : colors.textPrimary;

    final outerStrokeWidth = math.max(1.25, radius * 0.08);
    final outerRadius = radius - outerStrokeWidth / 2;

    // 1. Plate disc fill.
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );

    // 2. Outer calibrated rim.
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = inkColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = outerStrokeWidth
        ..isAntiAlias = true,
    );

    // 3. Double outer rim (Centurion & Master plates).
    if (spec.hasDoubleRim && radius >= 8) {
      final innerRimWidth = math.max(0.85, radius * 0.042);
      canvas.drawCircle(
        center,
        radius * 0.82,
        Paint()
          ..color = inkColor.withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = innerRimWidth
          ..isAntiAlias = true,
      );
    }

    // 4. Perimeter calibration ticks.
    if (spec.tickCount > 0 && radius >= 12) {
      final tickOuter = spec.hasDoubleRim ? radius * 0.79 : radius * 0.90;
      final tickInner = spec.hasDoubleRim ? radius * 0.72 : radius * 0.82;
      final tickPaint = Paint()
        ..color = inkColor.withValues(alpha: 0.52)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(0.75, radius * 0.022)
        ..isAntiAlias = true;

      for (var i = 0; i < spec.tickCount; i++) {
        final angle = -math.pi / 2 + (2 * math.pi * i / spec.tickCount);
        final cosA = math.cos(angle);
        final sinA = math.sin(angle);
        final isQuarter = spec.tickCount >= 12 && i % (spec.tickCount ~/ 4) == 0;
        final inner = isQuarter ? tickInner - radius * 0.02 : tickInner;
        canvas.drawLine(
          Offset(center.dx + cosA * inner, center.dy + sinA * inner),
          Offset(center.dx + cosA * tickOuter, center.dy + sinA * tickOuter),
          tickPaint,
        );
      }
    }

    // 5. Recessed inner hub ring (dashed for veteran tier 50/75).
    if (radius >= 10) {
      final hubRadius = radius * 0.55;
      final hubStroke = math.max(0.8, radius * 0.03);
      if (spec.hasDashedHub) {
        _drawDashedCircle(
          canvas: canvas,
          center: center,
          radius: hubRadius,
          dashCount: 18,
          dashFraction: 0.56,
          paint: Paint()
            ..color = inkColor.withValues(alpha: 0.68)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = hubStroke
            ..isAntiAlias = true,
        );
      } else {
        canvas.drawCircle(
          center,
          hubRadius,
          Paint()
            ..color = subtleColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = hubStroke
            ..isAntiAlias = true,
        );
      }
    }

    // 6. Collar bolts on the bolt circle.
    if (spec.boltCount > 0 && radius >= 10) {
      final boltCircleRadius = radius * 0.65;
      final boltRadius = math.max(1.0, radius * 0.036);
      final boltPaint = Paint()
        ..color = inkColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;

      for (var i = 0; i < spec.boltCount; i++) {
        final angle = -math.pi / 2 + (2 * math.pi * i / spec.boltCount);
        final boltCenter = Offset(
          center.dx + math.cos(angle) * boltCircleRadius,
          center.dy + math.sin(angle) * boltCircleRadius,
        );
        canvas.drawCircle(boltCenter, boltRadius, boltPaint);
      }
    }

    // 7. Subtle rank notches for Master Plates (150, 200, 250, ...).
    if (spec.masterRank > 0 && radius >= 14) {
      final notchCount = math.min(spec.masterRank, 6);
      final notchPaint = Paint()
        ..color = inkColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.0, radius * 0.032)
        ..isAntiAlias = true;

      const spread = 0.14;
      final startOffset = -((notchCount - 1) * spread) / 2;
      final notchInner = radius * 0.47;
      final notchOuter = radius * 0.54;

      for (var i = 0; i < notchCount; i++) {
        final angle = -math.pi / 2 + startOffset + i * spread;
        final cosA = math.cos(angle);
        final sinA = math.sin(angle);
        canvas.drawLine(
          Offset(center.dx + cosA * notchInner, center.dy + sinA * notchInner),
          Offset(center.dx + cosA * notchOuter, center.dy + sinA * notchOuter),
          notchPaint,
        );
      }
    }

    // 8. Central 50 mm barbell sleeve bore ring & stamped numeral.
    if (showLabel) {
      final boreRadius = radius * 0.44;
      canvas.drawCircle(
        center,
        boreRadius,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        center,
        boreRadius,
        Paint()
          ..color = subtleColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.75, radius * 0.025)
          ..isAntiAlias = true,
      );
      _paintStampLabel(
        canvas: canvas,
        center: center,
        side: side,
        color: labelColor,
      );
    } else {
      final boreRadius = math.max(2.0, radius * 0.29);
      canvas.drawCircle(
        center,
        boreRadius,
        Paint()
          ..color = colors.card
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        center,
        boreRadius,
        Paint()
          ..color = inkColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, radius * 0.11)
          ..isAntiAlias = true,
      );
    }
  }

  void _paintLocked(Canvas canvas, Offset center, double radius, double side) {
    final outerStrokeWidth = math.max(1.25, radius * 0.07);
    final outerRadius = radius - outerStrokeWidth / 2;
    final trackColor = colors.track.withValues(alpha: 0.55);
    final mutedText = colors.textMuted.withValues(alpha: 0.55);

    _drawDashedCircle(
      canvas: canvas,
      center: center,
      radius: outerRadius,
      dashCount: radius < 16 ? 10 : 18,
      dashFraction: 0.52,
      paint: Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = outerStrokeWidth
        ..isAntiAlias = true,
    );

    if (radius >= 10) {
      canvas.drawCircle(
        center,
        radius * 0.44,
        Paint()
          ..color = colors.track.withValues(alpha: 0.38)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.75, radius * 0.025)
          ..isAntiAlias = true,
      );
    }

    if (showLabel) {
      _paintStampLabel(
        canvas: canvas,
        center: center,
        side: side,
        color: mutedText,
      );
    }
  }

  void _paintStampLabel({
    required Canvas canvas,
    required Offset center,
    required double side,
    required Color color,
  }) {
    final label = spec.stampLabel;
    final factor = switch (label.length) {
      <= 2 => 0.28,
      3 => 0.23,
      _ => 0.185,
    };
    final fontSize = math.max(7.0, side * factor);
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: AppText.mono,
          fontSize: fontSize,
          height: 1.0,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.03 * fontSize,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: color,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    textPainter.paint(
      canvas,
      Offset(
        center.dx - textPainter.width / 2,
        center.dy - textPainter.height / 2,
      ),
    );
  }

  void _drawDashedCircle({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required int dashCount,
    required double dashFraction,
    required Paint paint,
  }) {
    if (radius <= 0 || dashCount <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final step = (2 * math.pi) / dashCount;
    final sweep = step * dashFraction.clamp(0.1, 0.9);
    for (var i = 0; i < dashCount; i++) {
      final start = -math.pi / 2 + i * step;
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant PlateTokenPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.spec != spec ||
      oldDelegate.unlocked != unlocked ||
      oldDelegate.useChampagneAccent != useChampagneAccent ||
      oldDelegate.showLabel != showLabel;
}

/// Compact 24–28 px inline pill showing a miniature plate icon and its stamped
/// workout milestone count, for Training Crew standings and feed cards.
class PlateTokenPill extends StatelessWidget {
  final MilestoneTokenSpec spec;
  final bool useChampagneAccent;
  final double height;

  const PlateTokenPill({
    super.key,
    required this.spec,
    this.useChampagneAccent = false,
    this.height = 26,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bg = useChampagneAccent ? colors.tertiaryContainer : colors.surface;
    final border = useChampagneAccent
        ? colors.tertiary.withValues(alpha: 0.45)
        : colors.border;
    final fg = useChampagneAccent ? colors.tertiary : colors.textPrimary;

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlateTokenGraphic(
            spec: spec,
            size: 16,
            unlocked: true,
            useChampagneAccent: useChampagneAccent,
            showLabel: false,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              spec.stampLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: AppText.metricDelta.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
