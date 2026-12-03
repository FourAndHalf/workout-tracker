import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/plate_token.dart';
import '../data/models/milestone_token.dart';

/// Offscreen Paper & Ink PNG renderer for shareable Calibrated Foundry Plate
/// milestone cards.
class TokenCardRenderer {
  const TokenCardRenderer();

  static const double _designWidth = 1080;
  static const double _designHeight = 1350;

  Future<Uint8List> renderPng(
    EarnedMilestoneToken token, {
    String? athleteName,
    ui.Brightness brightness = ui.Brightness.dark,
    int width = 1080,
    int height = 1350,
  }) async {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('width and height must be positive');
    }

    final colors = brightness == ui.Brightness.dark
        ? AppColors.dark
        : AppColors.light;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    canvas.save();
    canvas.scale(width / _designWidth, height / _designHeight);
    _paintCard(
      canvas: canvas,
      colors: colors,
      token: token,
      athleteName: athleteName,
    );
    canvas.restore();

    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(width, height);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode token card PNG');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  void _paintCard({
    required ui.Canvas canvas,
    required AppColors colors,
    required EarnedMilestoneToken token,
    String? athleteName,
  }) {
    // 1. Canvas background.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _designWidth, _designHeight),
      Paint()..color = colors.background,
    );

    // 2. Inner Paper & Ink AppCard frame.
    const cardInset = 56.0;
    const cardRect = Rect.fromLTWH(
      cardInset,
      cardInset,
      _designWidth - cardInset * 2,
      _designHeight - cardInset * 2,
    );
    final cardRRect = RRect.fromRectAndRadius(
      cardRect,
      const Radius.circular(48),
    );
    canvas.drawRRect(cardRRect, Paint()..color = colors.card);
    canvas.drawRRect(
      cardRRect,
      Paint()
        ..color = colors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // 3. Top micro-label.
    final microPainter = _layoutText(
      text: 'FOUNDRY MILESTONE · TRAINING LOG',
      maxWidth: 840,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: AppText.family,
        fontSize: 21,
        height: 26 / 21,
        fontWeight: FontWeight.w600,
        letterSpacing: 2.2,
        color: colors.textMuted,
      ),
    );
    microPainter.paint(
      canvas,
      Offset((_designWidth - microPainter.width) / 2, 124),
    );

    // 4. Center hero plate (480 x 480) with champagne accent.
    const plateSize = 480.0;
    const plateTop = 218.0;
    canvas.save();
    canvas.translate((_designWidth - plateSize) / 2, plateTop);
    PlateTokenPainter(
      colors: colors,
      spec: token.spec,
      unlocked: true,
      useChampagneAccent: true,
      showLabel: true,
    ).paint(canvas, const Size(plateSize, plateSize));
    canvas.restore();

    // 5. Title & subtitle.
    final titlePainter = _layoutText(
      text: token.spec.title,
      maxWidth: 840,
      maxLines: 2,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: AppText.family,
        fontSize: 54,
        height: 62 / 54,
        fontWeight: FontWeight.w600,
        letterSpacing: -1.1,
        color: colors.textPrimary,
      ),
    );
    const titleTop = 748.0;
    titlePainter.paint(
      canvas,
      Offset((_designWidth - titlePainter.width) / 2, titleTop),
    );

    final count = token.spec.milestoneCount;
    final subtitle = '$count ${count == 1 ? 'workout' : 'workouts'} logged';
    final subtitlePainter = _layoutText(
      text: subtitle,
      maxWidth: 840,
      maxLines: 1,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: AppText.family,
        fontSize: 30,
        height: 38 / 30,
        fontWeight: FontWeight.w400,
        color: colors.textSecondary,
      ),
    );
    final subtitleTop = titleTop + titlePainter.height + 16;
    subtitlePainter.paint(
      canvas,
      Offset((_designWidth - subtitlePainter.width) / 2, subtitleTop),
    );

    // 6. Bottom hairline-separated metadata ledger.
    const ledgerLeft = 120.0;
    const ledgerRight = _designWidth - 120.0;
    const ledgerWidth = ledgerRight - ledgerLeft;
    const ledgerTop = 1044.0;
    const colWidth = ledgerWidth / 3;
    const rowTop = 1094.0;
    const rowBottom = 1208.0;

    final dividerPaint = Paint()
      ..color = colors.divider
      ..strokeWidth = 1.5;

    canvas.drawLine(
      const Offset(ledgerLeft, ledgerTop),
      const Offset(ledgerRight, ledgerTop),
      dividerPaint,
    );

    // Subtle vertical hairlines between the 3 ledger columns.
    canvas.drawLine(
      const Offset(ledgerLeft + colWidth, rowTop),
      const Offset(ledgerLeft + colWidth, rowBottom),
      dividerPaint,
    );
    canvas.drawLine(
      const Offset(ledgerLeft + colWidth * 2, rowTop),
      const Offset(ledgerLeft + colWidth * 2, rowBottom),
      dividerPaint,
    );

    final resolvedAthlete = athleteName?.trim().isNotEmpty == true
        ? athleteName!.trim()
        : 'Training Log';

    _paintLedgerCell(
      canvas: canvas,
      colors: colors,
      left: ledgerLeft,
      width: colWidth,
      top: rowTop + 6,
      label: 'MILESTONE',
      value: token.spec.stampLabel,
    );
    _paintLedgerCell(
      canvas: canvas,
      colors: colors,
      left: ledgerLeft + colWidth,
      width: colWidth,
      top: rowTop + 6,
      label: 'UNLOCKED',
      value: _formatIsoDate(token.unlockedAt),
    );
    _paintLedgerCell(
      canvas: canvas,
      colors: colors,
      left: ledgerLeft + colWidth * 2,
      width: colWidth,
      top: rowTop + 6,
      label: 'LOGGED BY',
      value: resolvedAthlete,
    );
  }

  void _paintLedgerCell({
    required ui.Canvas canvas,
    required AppColors colors,
    required double left,
    required double width,
    required double top,
    required String label,
    required String value,
  }) {
    final maxTextWidth = width - 24;
    final labelPainter = _layoutText(
      text: label,
      maxWidth: maxTextWidth,
      maxLines: 1,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: AppText.family,
        fontSize: 19,
        height: 24 / 19,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.8,
        color: colors.textMuted,
      ),
    );
    labelPainter.paint(
      canvas,
      Offset(left + (width - labelPainter.width) / 2, top),
    );

    final valuePainter = _layoutText(
      text: value,
      maxWidth: maxTextWidth,
      maxLines: 1,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: AppText.mono,
        fontSize: 30,
        height: 36 / 30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        fontFeatures: const [ui.FontFeature.tabularFigures()],
        color: colors.textPrimary,
      ),
    );
    valuePainter.paint(
      canvas,
      Offset(
        left + (width - valuePainter.width) / 2,
        top + labelPainter.height + 16,
      ),
    );
  }

  TextPainter _layoutText({
    required String text,
    required double maxWidth,
    required TextStyle style,
    TextAlign textAlign = TextAlign.left,
    int maxLines = 1,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '…',
    );
    painter.layout(maxWidth: maxWidth);
    return painter;
  }

  static String _formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
