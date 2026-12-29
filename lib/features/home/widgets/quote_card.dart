import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../home_providers.dart';
import '../quote_icons.dart';

/// Today's quote with its dotted icon. `QuoteCardRenderer.kt` draws the same
/// card for the Android widgets; keep the two in step.
class QuoteCard extends StatelessWidget {
  final MotivationQuote quote;
  final QuoteIcon icon;

  const QuoteCard({super.key, required this.quote, required this.icon});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: EdgeInsets.zero,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 132),
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Padding(
              // The right side keeps long quotes clear of the icon.
              padding: const EdgeInsets.fromLTRB(20, 16, 82, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(quote.quote, style: textTheme.bodyLarge),
                  const SizedBox(height: 4),
                  Text(
                    quote.source,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(width: 34, height: 2, color: colors.accent),
                ],
              ),
            ),
            Positioned(
              top: icon.hanging ? 0 : 16,
              right: 22,
              child: DotIcon(icon: icon, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints a [QuoteIcon]. Decorative, so screen readers skip it.
class DotIcon extends StatelessWidget {
  final QuoteIcon icon;
  final Color color;

  /// Distance between dot centres.
  final double pitch;

  const DotIcon({
    super.key,
    required this.icon,
    required this.color,
    this.pitch = 3.2,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(icon.rows.first.length * pitch, icon.rows.length * pitch),
    painter: _DotIconPainter(icon, color, pitch),
  );
}

class _DotIconPainter extends CustomPainter {
  final QuoteIcon icon;
  final Color color;
  final double pitch;

  const _DotIconPainter(this.icon, this.color, this.pitch);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final (y, row) in icon.rows.indexed) {
      for (var x = 0; x < row.length; x++) {
        if (row[x] != '#') continue;
        canvas.drawCircle(
          Offset((x + 0.5) * pitch, (y + 0.5) * pitch),
          pitch * 0.44,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DotIconPainter old) =>
      old.icon != icon || old.color != color || old.pitch != pitch;
}
