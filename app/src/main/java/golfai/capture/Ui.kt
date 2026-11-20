package golfai.capture

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.TextView
import kotlin.math.cos
import kotlin.math.sin

/** The look from docs/UI_SPEC.md: white, one golf green accent, hairlines, no shadows or gradients. */
object Look {
    val background = Color.parseColor("#FFFFFF")
    val surface = Color.parseColor("#F6F6F3")
    val hairline = Color.parseColor("#E4E4DE")
    val text = Color.parseColor("#141414")
    val secondary = Color.parseColor("#6B6B66")
    val green = Color.parseColor("#1F6B47")
    val pale = Color.parseColor("#E7F1EB")
    val warning = Color.parseColor("#B4691F")
    val danger = Color.parseColor("#B3261E")
    val glass = Color.argb(235, 255, 255, 255) // the "white translucent" pills over the camera

    val semibold: Typeface = Typeface.create(Typeface.DEFAULT, 600, false)
    const val motionMs = 220L
}

fun Context.dp(v: Number) = (v.toFloat() * resources.displayMetrics.density).toInt()

/** A flat shape: [radiusDp] < 0 means fully rounded (pill). A solid fill; GradientDrawable is only the class name. */
fun Context.shape(fill: Int, radiusDp: Int = -1, stroke: Int? = Look.hairline) = GradientDrawable().apply {
    setColor(fill)
    cornerRadius = if (radiusDp < 0) 999f * resources.displayMetrics.density else dp(radiusDp).toFloat()
    if (stroke != null) setStroke(dp(1).coerceAtLeast(1), stroke)
}

fun Context.label(sizeSp: Float, color: Int = Look.text, bold: Boolean = false, numbers: Boolean = false) = TextView(this).apply {
    textSize = sizeSp
    setTextColor(color)
    if (bold) typeface = Look.semibold
    if (numbers) fontFeatureSettings = "tnum"
    includeFontPadding = false
}

fun Context.pill(text: String, fill: Int = Look.glass, color: Int = Look.text) = label(15f, color).apply {
    this.text = text
    background = shape(fill)
    gravity = Gravity.CENTER
    setPadding(dp(16), dp(9), dp(16), dp(9))
}

fun frame(w: Int, h: Int, gravity: Int) = FrameLayout.LayoutParams(w, h, gravity)

/** Cards slide up and fade in, 220 ms ease-out. Nothing bounces. */
fun View.slideIn() {
    animate().cancel()
    alpha = 0f
    translationY = context.dp(16).toFloat()
    visibility = View.VISIBLE
    animate().alpha(1f).translationY(0f).setDuration(Look.motionMs).setInterpolator(DecelerateInterpolator()).start()
}

fun View.fadeOut(then: () -> Unit = {}) {
    animate().cancel()
    animate().alpha(0f).setDuration(Look.motionMs).setInterpolator(DecelerateInterpolator())
        .withEndAction { visibility = View.GONE; then() }.start()
}

fun greenSwitchColors(): Pair<ColorStateList, ColorStateList> {
    val states = arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf())
    return ColorStateList(states, intArrayOf(Look.green, Look.background)) to
        ColorStateList(states, intArrayOf(Look.pale, Look.hairline))
}

/** The settings gear, drawn so the app needs no icon font. */
class GearIcon(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Look.text
        style = Paint.Style.STROKE
        strokeWidth = context.dp(2).toFloat()
        strokeCap = Paint.Cap.ROUND
    }

    override fun onDraw(canvas: Canvas) {
        val cx = width / 2f
        val cy = height / 2f
        val r = width * 0.2f
        canvas.drawCircle(cx, cy, r, paint)
        canvas.drawCircle(cx, cy, r * 0.35f, paint)
        for (i in 0 until 8) {
            val a = Math.PI * i / 4
            canvas.drawLine(
                cx + (r * cos(a)).toFloat(), cy + (r * sin(a)).toFloat(),
                cx + (r * 1.45f * cos(a)).toFloat(), cy + (r * 1.45f * sin(a)).toFloat(), paint,
            )
        }
    }
}

/** Keeps its children at the camera's 16:9, so the drawn hitting area maps straight onto the frame. */
class AspectFrame(context: Context, private val ratio: Float = 16f / 9f) : FrameLayout(context) {
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val w = MeasureSpec.getSize(widthSpec)
        val h = MeasureSpec.getSize(heightSpec)
        val (fw, fh) = if (w / ratio <= h) w to (w / ratio).toInt() else (h * ratio).toInt() to h
        super.onMeasure(MeasureSpec.makeMeasureSpec(fw, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(fh, MeasureSpec.EXACTLY))
    }
}
