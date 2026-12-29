package com.fourandhalf.fitness_tracker

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.PathParser
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Paint and ink tokens the widget needs, from lib/core/theme/app_colors.dart. */
private class Palette(
    val card: Int,
    val surface: Int,
    val border: Int,
    /** `barMuted`: outlines of days not trained, visible against the card. */
    val dotOutline: Int,
    val primary: Int,
    val onPrimary: Int,
    val text: Int,
    val secondary: Int,
    /** Coral accent (design/DESIGN.md): the short line and today's ring, as on the Home tab. */
    val accent: Int,
)

private val LIGHT = Palette(
    card = 0xFFFFFFFF.toInt(), surface = 0xFFF2F1EE.toInt(), border = 0xFFE5E4E0.toInt(),
    dotOutline = 0xFFD5D4CF.toInt(),
    primary = 0xFF151515.toInt(), onPrimary = 0xFFFFFFFF.toInt(),
    text = 0xFF151515.toInt(), secondary = 0xFF5C5C58.toInt(),
    accent = 0xFFE4572E.toInt(),
)
private val DARK = Palette(
    card = 0xFF141416.toInt(), surface = 0xFF1C1C1F.toInt(), border = 0xFF26262A.toInt(),
    dotOutline = 0xFF36363B.toInt(),
    primary = 0xFFF2F2EF.toInt(), onPrimary = 0xFF141416.toInt(),
    text = 0xFFF2F2EF.toInt(), secondary = 0xFFA6A6A2.toInt(),
    accent = 0xFFFF7A59.toInt(),
)

// Lucide "check", drawn on a 24-unit grid.
private const val CHECK = "M20 6 9 17l-5-5"

private const val RADIUS = 24f
private const val DOT = 26f
private const val PAD_H = 20f
private const val ICON_RIGHT = 22f
/** Width kept clear of text on the right: the widest icon, its margin and a gap. */
private const val ICON_COLUMN = 82f
private const val RULE_WIDTH = 34f
private const val RULE_HEIGHT = 2f

/**
 * Paints the Home tab's quote card (and, for the 4x2 widget, the week dots) into a bitmap. RemoteViews can't load the bundled
 * Geist as text or draw dots, so the whole widget is drawn here with Home's look (`quote_card.dart`) and shown as one image.
 */
internal object QuoteCardRenderer {
    fun render(
        context: Context,
        widthDp: Float,
        heightDp: Float,
        quote: String,
        source: String,
        /** `QuoteIcon.encoded`: rows of `#` dots joined by `/`, with a leading `^` to hang from the top edge. Empty for none. */
        icon: String,
        /** Seven of done / today / missed / upcoming, or null for the quote card on its own. */
        states: List<String>?,
    ): Bitmap {
        val density = context.resources.displayMetrics.density
        val bitmap = Bitmap.createBitmap(
            (widthDp * density).roundToInt().coerceAtLeast(1),
            (heightDp * density).roundToInt().coerceAtLeast(1),
            Bitmap.Config.ARGB_8888,
        )
        val dark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val canvas = Canvas(bitmap)
        canvas.scale(density, density)
        val regular = ResourcesCompat.getFont(context, R.font.geist_regular) ?: Typeface.SANS_SERIF
        Painter(canvas, widthDp, heightDp, if (dark) DARK else LIGHT, regular).draw(quote, source, icon, states)
        return bitmap
    }

    private class Painter(
        val canvas: Canvas,
        val width: Float,
        val height: Float,
        val colors: Palette,
        val face: Typeface,
    ) {
        fun draw(quote: String, source: String, icon: String, states: List<String>?) {
            val rect = RectF(0.5f, 0.5f, width - 0.5f, height - 0.5f)
            canvas.drawRoundRect(rect, RADIUS, RADIUS, fill(colors.card))
            canvas.drawRoundRect(rect, RADIUS, RADIUS, stroke(colors.border, 1f))
            if (states == null) compact(quote, source, icon) else withWeek(quote, source, icon, states)
        }

        /** 4x1: quote and author centred, icon alongside. */
        private fun compact(quote: String, source: String, icon: String) {
            val pad = if (height < 64f) 6f else 12f
            val text = fit(quote, source, 13f, 9f, height - 2 * pad)
            drawText(text, (height - text.height) / 2)
            val hanging = icon.startsWith("^")
            val rows = iconRows(icon)
            val pitch = pitch(rows, 2.6f, if (hanging) height - pad else height - 2 * pad)
            drawIcon(rows, pitch, if (hanging) 0f else (height - rows.size * pitch) / 2)
        }

        /** 4x2: quote and author above a short coral line, then the week dots. */
        private fun withWeek(quote: String, source: String, icon: String, states: List<String>) {
            val tight = height < 150f
            val pad = if (tight) 10f else 16f
            val gap = if (tight) 8f else 14f
            val dotsTop = height - pad - DOT
            val ruleTop = dotsTop - gap - RULE_HEIGHT

            // On a short widget the line gives way before the quote gets hard to read.
            val ruled = fit(quote, source, 16f, 12f, ruleTop - gap + 2f - pad)
            val text = if (ruled.fits) ruled else fit(quote, source, 16f, 9f, dotsTop - gap - pad)
            if (ruled.fits) {
                canvas.drawRect(PAD_H, ruleTop, PAD_H + RULE_WIDTH, ruleTop + RULE_HEIGHT, fill(colors.accent))
            }
            drawText(text, (if (ruled.fits) ruleTop - gap + 2f else dotsTop - gap) - text.height)

            val rows = iconRows(icon)
            val iconTop = if (icon.startsWith("^")) 0f else pad
            drawIcon(rows, pitch(rows, 3.2f, dotsTop - gap - iconTop), iconTop)
            dots(states, dotsTop)
        }

        private inner class Text(val quote: StaticLayout, val source: String, val size: Float, val fits: Boolean) {
            // Home sets the author at 12 / 16 under a 16 quote, with a 4 gap.
            val sourceSize = max(9f, size * 0.75f)
            val sourceLine = sourceSize * 16f / 12f
            val gap = size / 4f
            val height = quote.height + gap + sourceLine
        }

        /** The largest text from [from] down to [to] that fits [available], or [to] cut short with an ellipsis. */
        private fun fit(quote: String, source: String, from: Float, to: Float, available: Float): Text {
            val textWidth = width - PAD_H - ICON_COLUMN
            var size = from
            while (size >= to) {
                val text = Text(quoteLayout(quote, size, textWidth, Int.MAX_VALUE), source, size, true)
                if (text.height <= available) return text
                size -= 0.5f
            }
            val full = Text(quoteLayout(quote, to, textWidth, Int.MAX_VALUE), source, to, false)
            val lineHeight = full.quote.height.toFloat() / full.quote.lineCount
            val lines = max(1, ((available - full.gap - full.sourceLine) / lineHeight).toInt())
            return Text(quoteLayout(quote, to, textWidth, lines), source, to, false)
        }

        private fun drawText(text: Text, top: Float) {
            canvas.save()
            canvas.translate(PAD_H, top)
            text.quote.draw(canvas)
            canvas.restore()

            val paint = textPaint(text.sourceSize, colors.secondary)
            val metrics = paint.fontMetrics
            val baseline = top + text.quote.height + text.gap +
                (text.sourceLine - (metrics.descent - metrics.ascent)) / 2 - metrics.ascent
            val shown = TextUtils.ellipsize(text.source, paint, width - PAD_H - ICON_COLUMN, TextUtils.TruncateAt.END)
            canvas.drawText(shown.toString(), PAD_H, baseline, paint)
        }

        private fun iconRows(icon: String) = icon.removePrefix("^").split("/").filter { it.isNotEmpty() }

        /** Distance between dot centres: [preferred], or less so the icon fits [available]. */
        private fun pitch(rows: List<String>, preferred: Float, available: Float) =
            if (rows.isEmpty()) preferred else min(preferred, available / rows.size)

        private fun drawIcon(rows: List<String>, pitch: Float, top: Float) {
            val left = width - ICON_RIGHT - (rows.maxOfOrNull { it.length } ?: 0) * pitch
            val paint = fill(colors.secondary)
            rows.forEachIndexed { y, row ->
                row.forEachIndexed { x, dot ->
                    if (dot == '#') canvas.drawCircle(left + (x + 0.5f) * pitch, top + (y + 0.5f) * pitch, pitch * 0.44f, paint)
                }
            }
        }

        private fun quoteLayout(quote: String, size: Float, width: Float, maxLines: Int): StaticLayout {
            val paint = textPaint(size, colors.text)
            val natural = paint.fontMetrics.descent - paint.fontMetrics.ascent
            return StaticLayout.Builder.obtain(quote, 0, quote.length, paint, width.toInt())
                .setLineSpacing(0f, (1.375f * size) / natural)
                .setIncludePad(false)
                .setMaxLines(maxLines)
                .setEllipsize(TextUtils.TruncateAt.END)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .build()
        }

        private fun textPaint(size: Float, color: Int) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = face
            textSize = size
            this.color = color
        }

        /** Home's week dots: filled with a check when trained, ringed for today, outlined otherwise. */
        private fun dots(states: List<String>, top: Float) {
            // First and last dots line up with the card's side padding.
            val step = (width - 2 * PAD_H - DOT) / 6f
            val cy = top + DOT / 2
            states.take(7).forEachIndexed { index, state ->
                val cx = PAD_H + DOT / 2 + step * index
                val r = DOT / 2
                when (state) {
                    "done" -> {
                        canvas.drawCircle(cx, cy, r - 0.5f, fill(colors.primary))
                        canvas.drawCircle(cx, cy, r - 0.5f, stroke(colors.primary, 1f))
                        val check = stroke(colors.onPrimary, 2f).apply {
                            strokeCap = Paint.Cap.ROUND
                            strokeJoin = Paint.Join.ROUND
                        }
                        canvas.save()
                        canvas.translate(cx - 7f, cy - 7f)
                        canvas.scale(14f / 24f, 14f / 24f)
                        canvas.drawPath(PathParser.createPathFromPathData(CHECK), check)
                        canvas.restore()
                    }
                    "today" -> {
                        canvas.drawCircle(cx, cy, r - 0.75f, fill(colors.surface))
                        canvas.drawCircle(cx, cy, r - 0.75f, stroke(colors.accent, 1.5f))
                    }
                    "missed" -> {
                        canvas.drawCircle(cx, cy, r - 0.5f, fill(colors.surface))
                        canvas.drawCircle(cx, cy, r - 0.5f, stroke(colors.dotOutline, 1f))
                    }
                    else -> canvas.drawCircle(cx, cy, r - 0.5f, stroke(colors.dotOutline, 1f))
                }
            }
        }

        private fun fill(color: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }

        private fun stroke(color: Int, width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = width
            this.color = color
        }
    }
}
