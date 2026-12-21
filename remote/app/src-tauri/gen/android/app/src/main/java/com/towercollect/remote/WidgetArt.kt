package com.towercollect.remote

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import android.graphics.Rect
import android.graphics.Typeface
import android.os.Build
import android.util.SizeF
import android.util.TypedValue
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import androidx.core.content.res.ResourcesCompat
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * What of the widgets is drawn rather than laid out: the numbers, in the app's lettering, and
 * the tower's hexagon. The launcher inflates a widget without this app's fonts (it ignores
 * fontFamily="@font/…"), so a number is a picture, and the widget says it aloud by its content
 * description. A picture too wide for its place is drawn smaller there (adjustViewBounds).
 *
 * One is made for each draw of a widget: a picture asked for twice (the same wave at two sizes)
 * is drawn once, and travels to the launcher once.
 */
class WidgetArt(private val context: Context) {
    private val drawn = HashMap<String, Bitmap>()

    /**
     * A number in the app's lettering, centred on the height of its digits. `line` is the size of
     * a larger one beside it: the picture is then as tall as that one's, and the two are level.
     */
    fun figure(text: String, sp: Float, color: Int, line: Float = sp): Bitmap = drawn.getOrPut("$text $sp $color $line") {
        val paint = lettering(px(sp), color)
        val bounds = Rect().also { paint.getTextBounds(text, 0, text.length, it) }
        // A comma's tail goes below the line: as much is left above, so a label beside it is level.
        val height = px(line) * (DIGIT + 2 * TAIL)
        picture(bounds.width() + 2f, height) { it.drawText(text, 1f - bounds.left, (height + paint.textSize * DIGIT) / 2, paint) }
    }

    /**
     * The tower's hexagon in a state's colour (styles.css .hex): round the tier, or with no
     * tier round the app's rising line. With a `gauge` (0 to 1) its edge is a measure: that much
     * of it is drawn in full, from the top and clockwise, over the rest drawn faint.
     */
    fun hexagon(tier: String?, sp: Float, color: Int, gauge: Float? = null): Bitmap {
        val percent = gauge?.let { (it.coerceIn(0f, 1f) * 100).roundToInt() }
        return drawn.getOrPut("hexagon $tier $sp $color $percent") { drawHexagon(tier, sp, ContextCompat.getColor(context, color), percent) }
    }

    private fun drawHexagon(tier: String?, sp: Float, ink: Int, percent: Int?): Bitmap {
        // The app's own drawing is 72 by 80.
        val unit = px(sp) / 72f
        val stroke = dp(if (percent == null) 2f else if (sp < LABELLED) 2.5f else 3f)
        // Drawn in from the picture's edge by half the stroke, so that its corners are whole.
        val reach = min(38f, 40f - stroke / 2 / unit)
        val half = reach * 34 / 38
        val edge = path(unit, 36f to 40 - reach, 36 + half to 40 - reach / 2, 36 + half to 40 + reach / 2, 36f to 40 + reach, 36 - half to 40 + reach / 2, 36 - half to 40 - reach / 2).apply { close() }
        return picture(72 * unit, 80 * unit) { canvas ->
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeJoin = Paint.Join.ROUND; strokeCap = Paint.Cap.ROUND }
            fun faint(alpha: Int) = ink and 0x00FFFFFF or (alpha shl 24)
            paint.style = Paint.Style.FILL
            paint.color = faint(FILL)
            canvas.drawPath(edge, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = stroke
            if (percent != null && percent < 100) {
                paint.color = faint(REST)
                canvas.drawPath(edge, paint)
                val all = PathMeasure(edge, true)
                val come = Path().also { all.getSegment(0f, all.length * percent / 100, it, true) }
                paint.color = ink
                if (percent > 0) canvas.drawPath(come, paint)
            } else {
                paint.color = ink
                canvas.drawPath(edge, paint)
            }
            if (tier == null) {
                paint.strokeWidth = dp(2.3f)
                canvas.drawPath(path(unit, 12f to 54f, 26.5f to 43.5f, 37.5f to 48f, 57f to 27f), paint)
                paint.style = Paint.Style.FILL
                canvas.drawCircle(57 * unit, 27 * unit, dp(2.8f), paint)
            } else {
                tier(canvas, tier, unit, labelled = sp >= LABELLED)
            }
        }
    }

    /** "Tier" over the number, the two centred in the hexagon. */
    private fun tier(canvas: Canvas, tier: String, unit: Float, labelled: Boolean) {
        val number = lettering((if (labelled) 28f else 34f) * unit, R.color.text).apply { textAlign = Paint.Align.CENTER }
        val label = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ContextCompat.getColor(context, R.color.muted)
            textSize = max(13 * unit, px(LEAST))
            textAlign = Paint.Align.CENTER
        }
        val numberHeight = number.textSize * DIGIT
        val labelHeight = if (labelled) label.textSize * DIGIT else 0f
        val gap = if (labelled) 7 * unit else 0f
        val top = (80 * unit - labelHeight - gap - numberHeight) / 2
        if (labelled) canvas.drawText(context.getString(R.string.widget_tier_label), 36 * unit, top + labelHeight, label)
        canvas.drawText(tier, 36 * unit, top + labelHeight + gap + numberHeight, number)
    }

    private fun lettering(size: Float, color: Int) = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = font(context)
        textSize = size
        this.color = ContextCompat.getColor(context, color)
    }

    private fun path(unit: Float, vararg points: Pair<Float, Float>) = Path().apply {
        points.forEachIndexed { at, (x, y) -> if (at == 0) moveTo(x * unit, y * unit) else lineTo(x * unit, y * unit) }
    }

    private fun picture(width: Float, height: Float, draw: (Canvas) -> Unit): Bitmap {
        val metrics = context.resources.displayMetrics
        val bitmap = Bitmap.createBitmap(metrics, max(1, ceil(width).toInt()), max(1, ceil(height).toInt()), Bitmap.Config.ARGB_8888)
        draw(Canvas(bitmap))
        return bitmap
    }

    private fun dp(value: Float) = value * context.resources.displayMetrics.density

    /** How much larger the phone has its text, up to where a widget has no more room to give. */
    val scale: Float = min(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 12f, context.resources.displayMetrics) / dp(12f), LARGEST_TEXT)

    private fun px(sp: Float) = dp(sp) * scale

    /**
     * The first of some words, the fullest before the briefer, with room for it in a width (dp);
     * and the size (sp) it has room at. The last of them, where there is room for none.
     */
    fun fitting(room: Float, words: List<String>): Pair<String, Float> {
        for (said in words) for (sp in listOf(12f, 11.5f, LEAST)) if (width(said, sp) <= room) return said to sp
        return words.last() to LEAST
    }

    /** How wide some words are (dp), laid out at a size. */
    fun width(text: String, sp: Float): Float = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = px(sp) }.measureText(text) / context.resources.displayMetrics.density

    /** How wide a drawn figure is (dp). */
    fun width(picture: Bitmap): Float = picture.width / context.resources.displayMetrics.density

    /** Text laid out, not drawn, at the size the drawn figures go by. */
    fun size(views: RemoteViews, sp: Float, vararg ids: Int) {
        for (id in ids) views.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_PX, px(sp))
    }

    companion object {
        /** Of the font's size: how tall its digits stand, and how far a comma goes below them. */
        private const val DIGIT = 0.69f
        private const val TAIL = 0.15f

        /** The hexagon's fill: its colour at 9%. */
        private const val FILL = 23

        /** What of the hexagon's edge is yet to come, as a gauge: its colour at 28%. */
        private const val REST = 71

        /** The smallest text there is (sp). */
        const val LEAST = 11f

        /** The largest text (against the usual) at which a widget still has room for a line more. */
        const val ROOMY = 1.3f

        /** The smallest hexagon with room for the word over its number. */
        private const val LABELLED = 42f
        private const val LARGEST_TEXT = 1.2f

        private var oxanium: Typeface? = null

        private fun font(context: Context): Typeface =
            oxanium ?: try {
                ResourcesCompat.getFont(context, R.font.oxanium)
            } catch (missing: Exception) {
                null
            }.let { it ?: Typeface.DEFAULT_BOLD }.also { oxanium = it }

        /**
         * A widget's views at each size (dp, width and height; 16 at most) it is drawn
         * differently from. Of those that fit, the launcher shows the one nearest the widget's
         * own size, so a size is listed again wherever a smaller one would come nearer. Android
         * before 12 takes one, drawn for `usual` (and so does any, when not `whole`).
         */
        fun sized(sizes: List<Pair<Int, Int>>, usual: Pair<Int, Int>, whole: Boolean, draw: (width: Int, height: Int) -> RemoteViews): RemoteViews {
            if (Build.VERSION.SDK_INT < 31 || !whole) return draw(usual.first, usual.second)
            return RemoteViews(sizes.associate { (width, height) -> SizeF(width.toFloat(), height.toFloat()) to draw(width, height) })
        }
    }
}
