package app.guga.watch

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.TextUtils
import android.view.View

const val INK = Color.WHITE
const val SUB = 0xFFB9B3BD.toInt()
const val DARK = 0xFF231A20.toInt()
const val SURFACE = 0xFF26222B.toInt()
const val TRACK = 0xFF2C2831.toInt()
const val PINK = 0xFFFFB3C7.toInt()
const val GREEN = 0xFF9DE6B0.toInt()

/** 设计稿 output/design/watch/guga-watch-v3 的画布：372×430，OPPO Watch 2 42mm 的物理像素。 */
const val DW = 372f
const val DH = 430f

/** 课程色兑一半白：深色字压得住，黑底上也不刺眼。 */
fun pastel(hex: String): Int {
    val c = runCatching { Color.parseColor(hex) }.getOrDefault(0xFF448AFF.toInt())
    fun mix(v: Int) = v + (255 - v) / 2
    return Color.rgb(mix(Color.red(c)), mix(Color.green(c)), mix(Color.blue(c)))
}

/** 按设计稿坐标画图的小工具，主界面和提醒页共用。 */
class Brush {
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE; strokeWidth = 8f; strokeCap = Paint.Cap.ROUND
    }
    private val text = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val faces = HashMap<Int, Typeface>()
    private val path = Path()
    private val square = Path().apply {
        moveTo(186f, 9f); lineTo(291f, 9f)
        arcTo(219f, 9f, 363f, 153f, -90f, 90f, false); lineTo(363f, 349f)
        arcTo(219f, 277f, 363f, 421f, 0f, 90f, false); lineTo(81f, 421f)
        arcTo(9f, 277f, 153f, 421f, 90f, 90f, false); lineTo(9f, 81f)
        arcTo(9f, 9f, 153f, 153f, 180f, 90f, false); close()
    }
    private var ring = square
    private val measure = PathMeasure(ring, true)

    /** 圆屏的进度贴着圆边走；[radius] 是设计稿单位，画布中心就是屏幕中心。 */
    fun round(radius: Float) {
        ring = Path().apply {
            addArc(DW / 2 - radius, DH / 2 - radius, DW / 2 + radius, DH / 2 + radius, -90f, 359.99f)
            close()
        }
        measure.setPath(ring, true)
    }

    private fun face(weight: Int) = faces.getOrPut(weight) {
        if (Build.VERSION.SDK_INT >= 28) Typeface.create(Typeface.DEFAULT, weight, false)
        else if (weight >= 600) Typeface.DEFAULT_BOLD
        else if (weight >= 500) Typeface.create("sans-serif-medium", Typeface.NORMAL)
        else Typeface.DEFAULT
    }

    /** [align]：-1 左、0 中、1 右。超过 [max] 先缩到八成，还放不下就省略号。 */
    fun text(c: Canvas, x: Float, y: Float, s: String, size: Float, color: Int = INK, weight: Int = 400,
             align: Int = -1, max: Float = 0f) {
        text.typeface = face(weight); text.color = color; text.textSize = size
        var shown: CharSequence = s
        if (max > 0) {
            val w = text.measureText(s)
            if (w > max) {
                text.textSize = size * (max / w).coerceAtLeast(.8f)
                shown = TextUtils.ellipsize(s, text, max, TextUtils.TruncateAt.END)
            }
        }
        val w = text.measureText(shown, 0, shown.length)
        c.drawText(shown, 0, shown.length, x - when (align) { -1 -> 0f; 0 -> w / 2; else -> w }, y, text)
    }

    fun box(c: Canvas, x: Float, y: Float, w: Float, h: Float, r: Float, color: Int) {
        fill.color = color
        c.drawRoundRect(x, y, x + w, y + h, r, r, fill)
    }

    fun dot(c: Canvas, x: Float, y: Float, r: Float, color: Int) {
        fill.color = color
        c.drawCircle(x, y, r, fill)
    }

    /** 贴着屏幕边走一圈的进度，从顶部正中顺时针；圆屏见 [round]。 */
    fun edge(c: Canvas, progress: Float, color: Int) {
        stroke.color = TRACK
        c.drawPath(ring, stroke)
        if (progress <= 0f) return
        path.rewind()
        measure.getSegment(0f, measure.length * progress.coerceAtMost(1f), path, true)
        stroke.color = color
        c.drawPath(path, stroke)
    }

    // 一格一个像素，放大时不插值：格子之间不会有细缝，边缘也不发虚。
    private val code by lazy {
        Bitmap.createBitmap(SiteCode.SIZE, SiteCode.SIZE, Bitmap.Config.ARGB_8888).apply {
            for (y in 0 until height) for (x in 0 until width)
                setPixel(x, y, if (SiteCode.dark(x, y)) Color.BLACK else Color.WHITE)
        }
    }
    private val sharp = Paint().apply { isFilterBitmap = false }

    /** 官网二维码连同白底，四周各留 4 格，扫码要求的最小留白。 */
    fun siteCode(c: Canvas, x: Float, y: Float, cell: Float) {
        val side = SiteCode.SIZE * cell
        val pad = 4 * cell
        box(c, x, y, side + 2 * pad, side + 2 * pad, 40f, Color.WHITE)
        c.drawBitmap(code, null, RectF(x + pad, y + pad, x + pad + side, y + pad + side), sharp)
    }

    /** 小咕嘎右边的气泡：大数字加单位。 */
    fun bubble(c: Canvas, big: String, unit: String, color: Int) {
        box(c, 216f, 104f, 120f, 104f, 30f, SURFACE)
        path.rewind()
        path.moveTo(218f, 146f); path.lineTo(200f, 158f); path.lineTo(218f, 168f); path.close()
        fill.color = SURFACE
        c.drawPath(path, fill)
        text(c, 276f, 160f, big, if (big.length > 2) 42f else 52f, color, 700, 0, 104f)
        text(c, 276f, 190f, unit, 23f, SUB, 400, 0, 108f)
    }
}

/** 按设计稿坐标作画的整屏视图：方屏撑满，圆屏缩进内接区域。角色动画只在亮屏可见时走。 */
abstract class Face(context: Context) : View(context) {
    protected val brush = Brush()
    protected var frame = 0
    private var hopAt = 0L
    protected val hop: Float
        get() = if (hopAt == 0L) 0f else (android.os.SystemClock.uptimeMillis() - hopAt).toFloat() / Pet.HOP
    private var scale = 1f
    private var left = 0f
    private var top = 0f
    private var running = false
    private val tick = object : Runnable {
        override fun run() {
            frame = (frame + 1) % 16
            invalidate()
            postDelayed(this, Pet.TICK)
        }
    }

    /** 调试包在方屏模拟器上看圆屏排版用。 */
    var round = false

    abstract fun paint(c: Canvas)

    init {
        // 有的表留着手机式的导航条，会把画面挤小。
        @Suppress("DEPRECATION")
        systemUiVisibility = SYSTEM_UI_FLAG_LAYOUT_STABLE or SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or SYSTEM_UI_FLAG_HIDE_NAVIGATION or
            SYSTEM_UI_FLAG_FULLSCREEN or SYSTEM_UI_FLAG_IMMERSIVE_STICKY
    }

    fun jump() { hopAt = android.os.SystemClock.uptimeMillis(); invalidate() }

    fun run(on: Boolean) {
        if (running == on) return
        running = on
        removeCallbacks(tick)
        if (on) { postDelayed(tick, Pet.TICK); jump() }
    }

    override fun onDetachedFromWindow() { run(false); super.onDetachedFromWindow() }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) {
        val fit = minOf(w / DW, h / DH)
        val round = round || resources.configuration.isScreenRound
        scale = if (round) fit * .84f else fit
        if (round) brush.round(minOf(w, h) / 2f / scale - 6)
        left = (w - DW * scale) / 2
        top = (h - DH * scale) / 2
    }

    protected fun dx(x: Float) = (x - left) / scale
    protected fun dy(y: Float) = (y - top) / scale
    protected fun distance(px: Float) = px / scale

    override fun onDraw(c: Canvas) {
        c.drawColor(Color.BLACK)
        c.save()
        c.translate(left, top)
        c.scale(scale, scale)
        paint(c)
        c.restore()
        if (hop in 0f..1f && hopAt != 0L) postInvalidateOnAnimation()
    }
}
