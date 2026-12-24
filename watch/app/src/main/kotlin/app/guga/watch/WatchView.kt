package app.guga.watch

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.GestureDetector
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.animation.DecelerateInterpolator
import android.widget.OverScroller
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import kotlin.math.abs
import kotlin.math.roundToInt

/** 主界面：此刻、今天、考试、关于四页左右滑；从「今天」点标题进入按日期查看。 */
class WatchView(context: Context, private val clock: () -> LocalDateTime,
                private val retry: () -> Unit, private val exit: () -> Unit,
                private val forget: () -> Unit) : Face(context) {
    var schedule: Schedule? = null
        set(value) { field = value; describe(); invalidate() }

    /** 没有课表时能不能收：缺什么就给对应的按钮。 */
    enum class Ready { YES, OFF, DENIED, NONE }
    var ready = Ready.YES
        set(value) { field = value; invalidate() }

    /** 有手机想同步：先问同不同意，同意后显示数字。 */
    var request: Pairing.Request? = null
        set(value) {
            if (value !== field && value != null) { managing = false; scanning = false; if (value.code == null) buzz() }
            field = value
            invalidate()
        }

    /** 同意过的手机名；长按屏幕可以断开。 */
    var paired: String? = null
    private var managing = false

    /** 手机还没装咕嘎：显示官网二维码。掏手机来扫要时间，屏幕保持亮着，一分钟后自己返回。 */
    private var scanning = false
        set(value) {
            if (field == value) return
            field = value
            keepScreenOn = value
            removeCallbacks(putAway)
            if (value) postDelayed(putAway, 60_000)
            describe()
            invalidate()
        }
    private val putAway = Runnable { scanning = false }

    /** 检查更新到哪一步了。查到新版就把更新内容翻开。 */
    var update: Updates.State = Updates.State.Idle
        set(value) {
            if (value === field) return
            if (value is Updates.State.Fresh && field is Updates.State.Checking) open(true)
            else if (value !is Updates.State.Fresh) reading = false
            field = value
            describe()
            invalidate()
        }
    /** 在看更新内容：有新版时看新版的，没有时看这一版的。 */
    private var reading = false
    private val version = BuildInfo.version(context)
    private val notes = BuildInfo.notes(context)

    private fun open(on: Boolean) { reading = on; scroll[READING] = 0f; describe(); invalidate() }

    /** 更新过程占满整屏，盖住四页。 */
    private val sheet get() = page == ABOUT && (reading || update.let {
        it is Updates.State.Loading || it is Updates.State.Asking || it is Updates.State.Failed })

    private fun buzz() = context.getSystemService(Vibrator::class.java)
        ?.vibrate(VibrationEffect.createOneShot(120, VibrationEffect.DEFAULT_AMPLITUDE))

    // 第一次收课表的过程：开始时刻、进度；收完后「收到了」停留到 [greetUntil]。
    private var since = 0L
    private var receiving: Float? = null
    private var greetUntil = 0L
    private var landing = false

    /** 已有课表时的更新在后台换掉就行，第一次收到或刚配好手机（[fresh]）才显示过程。 */
    fun link(progress: Float?, latest: Schedule?, fresh: Boolean) {
        if (landing) return
        if (progress != null || latest != null) scanning = false
        val now = SystemClock.uptimeMillis()
        val show = schedule == null || fresh
        if (show && progress != null) {
            if (receiving == null) since = now
            receiving = progress
        } else if (receiving != null && latest != null && latest !== schedule) {
            // 课表很小，一眨眼就收完；进度至少停一会儿，免得一闪而过。
            receiving = 1f
            landing = true
            postDelayed({
                landing = false
                receiving = null
                Pairing.fresh = false
                greetUntil = SystemClock.uptimeMillis() + 2_000
                schedule = latest
                jump()
                postDelayed({ jump() }, 2_000)
            }, (since + 800 - now).coerceAtLeast(0))
        } else {
            if (progress == null) receiving = null
            if (latest != null) schedule = latest
        }
        invalidate()
    }

    private var page = 0
    private var offset = 0f // 设计稿单位，正在拖动的横向位移
    private val scroll = FloatArray(6) // 四页加按日期查看、更新内容
    private val height = FloatArray(6)
    private var picked: LocalDate? = null // 非空时在按日期查看
    private var settle: ValueAnimator? = null
    private val scroller = OverScroller(context)
    private var sideways: Boolean? = null

    private val hm = DateTimeFormatter.ofPattern("H:mm")
    private fun weekday(d: LocalDate) = "周" + "一二三四五六日"[d.dayOfWeek.value - 1]
    private val slot get() = if (picked != null) DAY else if (sheet) READING else page

    // ───────── 画面 ─────────

    override fun paint(c: Canvas) {
        val s = schedule
        val now = clock()
        request?.let { return asking(c, it) }
        if (s == null || receiving != null) return waiting(c)
        if (SystemClock.uptimeMillis() < greetUntil) return greeting(c, s, now)
        if (managing) return manage(c)
        if (scroller.computeScrollOffset()) {
            moveTo(scroller.currY.toFloat())
            postInvalidateOnAnimation()
        }
        picked?.let { return dayPage(c, s, it, now) }
        if (sheet) return updating(c, now)
        for (i in 0..ABOUT) {
            val x = (i - page) * DW + offset
            if (abs(x) >= DW) continue
            c.save()
            c.translate(x, 0f)
            c.clipRect(0f, 0f, DW, DH)
            when (i) { 0 -> nowPage(c, s, now); 1 -> todayPage(c, s, now); 2 -> examPage(c, s, now); else -> aboutPage(c, now) }
            c.restore()
        }
        for (k in 0..ABOUT) brush.dot(c, 159f + k * 18, 401f, if (k == page) 5f else 4f, if (k == page) INK else 0xFF5D5763.toInt())
    }

    private fun header(c: Canvas, label: String, now: LocalDateTime) {
        brush.text(c, 48f, 64f, label, 24f, SUB, 500, max = 180f)
        brush.text(c, 324f, 64f, now.format(hm), 27f, INK, 600, 1)
    }

    private fun big(c: Canvas, color: Int, title: String, detail: String) {
        brush.box(c, 28f, 236f, 316f, 136f, 34f, color)
        brush.text(c, 52f, 298f, title, 44f, DARK, 700, max = 268f)
        brush.text(c, 52f, 340f, detail, 26f, DARK, 500, max = 268f)
    }

    private fun card(c: Canvas, y: Float, course: Course, dim: Boolean = false) {
        val color = pastel(course.color)
        brush.box(c, 28f, y, 316f, 84f, 26f, SURFACE)
        brush.box(c, 46f, y + 20, 8f, 44f, 4f, if (dim) 0xFF5D5763.toInt() else color)
        brush.text(c, 68f, y + 37, course.name, 29f, if (dim) SUB else INK, 600, max = 164f)
        brush.text(c, 68f, y + 68, course.place.ifEmpty { course.teacher }, 24f, SUB, max = 254f)
        brush.text(c, 322f, y + 37, course.startText, 26f, if (dim) SUB else color, 600, 1, 84f)
    }

    private fun nowPage(c: Canvas, s: Schedule, now: LocalDateTime) {
        when (val m = s.moment(now)) {
            is Moment.Before -> {
                val color = pastel(m.course.color)
                val passed = (LEAD - m.wait + now.second / 60f) / LEAD
                if (m.wait <= LEAD) brush.edge(c, passed, color)
                header(c, weekday(now.toLocalDate()), now)
                Pet.draw(c, if (m.wait <= LEAD) Mood.WAIT else Mood.LISTEN, 30f, 237f, 6f, frame, hop)
                if (m.wait < 60) brush.bubble(c, "${m.wait}", "分钟后", color)
                else brush.bubble(c, "%d:%02d".format(m.wait / 60, m.wait % 60), "小时后", color)
                val title = m.course.place.ifEmpty { m.course.name }
                big(c, color, title, "${m.course.startText} " + if (m.course.place.isEmpty()) m.course.teacher else m.course.name)
            }
            is Moment.During -> {
                val color = pastel(m.course.color)
                brush.edge(c, m.progress, color)
                header(c, "上课中", now)
                Pet.draw(c, Mood.WORK, 30f, 237f, 6f, frame, hop)
                brush.bubble(c, "${m.left}", "分钟下课", color)
                big(c, color, m.course.name, m.next?.let { "之后 ${it.startText} ${it.name}" } ?: "这是今天最后一节")
            }
            is Moment.Free -> {
                header(c, weekday(now.toLocalDate()), now)
                Pet.draw(c, Mood.HAPPY, 88f, 251f, 7f, frame, hop)
                brush.box(c, 28f, 250f, 316f, 122f, 34f, GREEN)
                brush.text(c, 186f, 304f, if (m.hadClass) "今天上完啦" else "今天没有课啦", 38f, DARK, 700, 0, 276f)
                val next = m.next?.let { (date, course) ->
                    val day = when (date) {
                        now.toLocalDate().plusDays(1) -> "明天"
                        now.toLocalDate().plusDays(2) -> "后天"
                        else -> if (date.isBefore(now.toLocalDate().plusDays(7))) weekday(date) else "${date.monthValue}.${date.dayOfMonth}"
                    }
                    "$day ${course.startText} ${course.name}"
                } ?: "接下来两周没有课"
                brush.text(c, 186f, 346f, next, 26f, DARK, 500, 0, 276f)
            }
        }
    }

    /** 标题栏以下可滚动的区域；[draw] 返回内容底边。 */
    private fun scrolling(c: Canvas, index: Int, from: Float, to: Float, draw: () -> Float) {
        c.save()
        c.clipRect(0f, from, DW, to)
        c.translate(0f, -scroll[index])
        height[index] = (draw() + 14 - to).coerceAtLeast(0f)
        c.restore()
        if (scroll[index] > height[index]) scroll[index] = height[index]
    }

    private fun todayPage(c: Canvas, s: Schedule, now: LocalDateTime) {
        header(c, "今天 ›", now)
        val minute = now.hour * 60 + now.minute
        val all = s.on(now.toLocalDate())
        val left = all.filter { it.end > minute }
        scrolling(c, 1, 78f, 386f) {
            brush.text(c, 48f, 120f, if (left.isEmpty()) (if (all.isEmpty()) "没有课" else "上完啦") else "还有 ${left.size} 节", 34f, INK, 700)
            if (all.size > left.size) brush.text(c, 48f, 154f, "已上完 ${all.size - left.size} 节", 24f, SUB)
            Pet.draw(c, if (left.isEmpty()) Mood.HAPPY else Mood.LISTEN, 216f, 181f, 4f, frame, hop)
            val first = left.firstOrNull()
            if (first == null) {
                // 今天没有剩下的课：把上过的列出来，没有就说下次什么时候。
                if (all.isEmpty()) {
                    brush.box(c, 28f, 180f, 316f, 108f, 32f, SURFACE)
                    brush.text(c, 186f, 242f, "点「今天」看别的日子", 26f, SUB, 400, 0, 276f)
                    288f
                } else {
                    all.forEachIndexed { i, it -> card(c, 180f + i * 94, it, dim = true) }
                    180f + all.size * 94 - 10
                }
            } else {
                brush.box(c, 28f, 180f, 316f, 108f, 32f, pastel(first.color))
                brush.text(c, 52f, 226f, first.name, 34f, DARK, 700, max = 180f)
                brush.text(c, 52f, 264f, first.place.ifEmpty { first.teacher }, 26f, DARK, 500, max = 268f)
                brush.text(c, 320f, 226f, first.startText, 29f, DARK, 700, 1, 84f)
                left.drop(1).forEachIndexed { i, it -> card(c, 298f + i * 94, it) }
                288f + (left.size - 1) * 94
            }
        }
    }

    private fun examPage(c: Canvas, s: Schedule, now: LocalDateTime) {
        val exams = s.upcomingExams(now)
        header(c, if (exams.size > 1) "考试 ${exams.size} 场" else "考试", now)
        val first = exams.firstOrNull()
        if (first == null) {
            Pet.draw(c, Mood.HAPPY, 88f, 251f, 7f, frame, hop)
            brush.box(c, 28f, 250f, 316f, 122f, 34f, SURFACE)
            brush.text(c, 186f, 322f, "近期没有考试", 34f, INK, 700, 0, 276f)
            return
        }
        scrolling(c, 2, 78f, 386f) {
            val (e, days) = first
            Pet.draw(c, Mood.WORK, 30f, 223f, 6f, frame, hop)
            when (days) {
                0 -> brush.bubble(c, "今天", "加油", PINK)
                1 -> brush.bubble(c, "明天", "早点睡", PINK)
                else -> brush.bubble(c, "$days", "天后", PINK)
            }
            brush.box(c, 28f, 222f, 316f, 150f, 34f, PINK)
            brush.text(c, 52f, 270f, e.name, 38f, DARK, 700, max = 268f)
            brush.text(c, 52f, 310f, "${e.date.monthValue}.${e.date.dayOfMonth} ${e.start}", 27f, DARK, 600, max = 268f)
            brush.text(c, 52f, 346f, listOf(e.place, if (e.seat.isEmpty()) "" else "座位 ${e.seat}")
                .filter { it.isNotEmpty() }.joinToString(" · "), 25f, DARK, 500, max = 268f)
            exams.drop(1).forEachIndexed { i, (x, left) ->
                card(c, 390f + i * 94, Course(x.name, if (left == 0) "今天" else "$left 天", "",
                    listOf("${x.date.monthValue}.${x.date.dayOfMonth} ${x.start}", x.place).joinToString(" "), "", x.color))
            }
            if (exams.size == 1) 372f else 380f + (exams.size - 1) * 94
        }
    }

    private fun dayPage(c: Canvas, s: Schedule, day: LocalDate, now: LocalDateTime) {
        header(c, "‹ " + (s.week(day)?.let { "第 $it 周" } ?: "假期"), now)
        val monday = day.minusDays(day.dayOfWeek.value - 1L)
        for (i in 0..6) {
            val d = monday.plusDays(i.toLong())
            val x = 54f + i * 44
            val on = d == day
            if (on) brush.box(c, x - 21, 80f, 42f, 80f, 21f, PINK)
            val today = d == now.toLocalDate()
            brush.text(c, x, 110f, "一二三四五六日"[i].toString(), 23f, if (on) DARK else if (today) PINK else SUB, 400, 0)
            brush.text(c, x, 143f, "${d.dayOfMonth}", 25f, if (on) DARK else if (today) PINK else INK, 600, 0)
        }
        val list = s.on(day)
        if (list.isEmpty()) {
            Pet.draw(c, Mood.SLEEP, 130f, 291f, 4f, frame, hop)
            brush.box(c, 28f, 290f, 316f, 70f, 26f, SURFACE)
            brush.text(c, 186f, 334f, "这天没有课", 27f, SUB, 400, 0)
            return
        }
        scrolling(c, DAY, 170f, 420f) {
            list.forEachIndexed { i, it -> card(c, 178f + i * 94, it) }
            168f + list.size * 94
        }
    }

    private fun aboutPage(c: Canvas, now: LocalDateTime) {
        val u = update
        header(c, "关于", now)
        Pet.draw(c, if (u is Updates.State.Latest || u is Updates.State.Fresh) Mood.HAPPY else Mood.LISTEN, 116f, 190f, 5f, frame, hop)
        fun card(fill: Int, ink: Int, title: String, shown: String) {
            brush.box(c, 28f, 189f, 316f, 104f, 34f, fill)
            brush.text(c, 186f, 234f, title, 32f, ink, 700, 0, 276f)
            brush.text(c, 186f, 271f, "版本 $shown", 24f, if (ink == INK) SUB else ink, 400, 0, 276f)
        }
        when (u) {
            is Updates.State.Latest -> { card(GREEN, DARK, "已经是最新版", version); button(c, 312f, "更新了什么", SURFACE, INK) }
            is Updates.State.Fresh -> { card(PINK, DARK, "有新版啦", u.info.version); button(c, 312f, "更新了什么", SURFACE, INK) }
            else -> {
                card(SURFACE, INK, "咕嘎手表版", version)
                if (u is Updates.State.Checking) button(c, 312f, "正在检查", SURFACE, SUB) else button(c, 312f, "检查更新", PINK, DARK)
            }
        }
    }

    private fun button(c: Canvas, y: Float, label: String, fill: Int, ink: Int) {
        brush.box(c, 76f, y, 220f, 62f, 31f, fill)
        brush.text(c, 186f, y + 41, label, 28f, ink, 700, 0, 196f)
    }

    private fun updating(c: Canvas, now: LocalDateTime) {
        val blue = pastel("#448aff")
        when (val u = update) {
            is Updates.State.Loading -> {
                brush.edge(c, u.part, blue)
                Pet.draw(c, Mood.WORK, 102f, 205f, 6f, frame, hop)
                notice(c, 204f, blue, DARK, "正在下载", "${(u.part * 100).roundToInt()}%")
            }
            is Updates.State.Asking -> {
                Pet.draw(c, Mood.WAIT, 102f, 185f, 6f, frame, hop)
                notice(c, 184f, PINK, DARK, "请点安装", "系统会问你要不要装", "再弹一次")
            }
            is Updates.State.Failed -> {
                Pet.draw(c, Mood.SLEEP, 102f, 185f, 6f, frame, hop)
                notice(c, 184f, SURFACE, INK, u.title, u.detail, "重试")
            }
            else -> {
                val fresh = (u as? Updates.State.Fresh)?.info
                header(c, if (fresh != null) "新版 ${fresh.version}" else "‹ $version 更新", now)
                val list = (fresh?.notes ?: notes).ifEmpty { listOf("这版没写更新内容") }
                scrolling(c, READING, 84f, if (fresh != null) 296f else 420f) {
                    val tall = list.size * 56f + 22
                    brush.box(c, 28f, 92f, 316f, tall, 30f, SURFACE)
                    list.forEachIndexed { i, line ->
                        brush.dot(c, 56f, 122f + i * 56, 5f, PINK)
                        brush.text(c, 74f, 131f + i * 56, line, 25f, INK, 500, max = 252f)
                    }
                    92f + tall
                }
                if (fresh != null) button(c, 306f, "更新", PINK, DARK)
            }
        }
    }

    /** 「关于」这一页和更新过程里的点按。 */
    private fun tapAbout(y: Float) {
        val u = update
        when {
            sheet && u is Updates.State.Loading -> {}
            sheet && u is Updates.State.Asking -> if (y > 300) Updates.install(context, u.info)
            sheet && u is Updates.State.Failed -> if (y > 300) { if (u.info == null) Updates.check(context) else Updates.install(context, u.info) }
            sheet && u is Updates.State.Fresh -> if (y > 300) Updates.install(context, u.info) else if (y < 78) back()
            sheet -> if (y < 78) back()
            y > 300 -> if (u is Updates.State.Latest || u is Updates.State.Fresh) open(true) else Updates.check(context)
        }
        jump()
    }

    private fun waiting(c: Canvas) {
        val part = receiving
        if (part != null) {
            val blue = pastel("#448aff")
            brush.edge(c, part, blue)
            Pet.draw(c, Mood.WORK, 102f, 205f, 6f, frame, hop)
            notice(c, 204f, blue, DARK, "正在收课表", "别走太远")
            return
        }
        if (scanning) {
            brush.siteCode(c, 38f, 24f, 8f)
            brush.text(c, 186f, 358f, "手机扫码下载咕嘎", 30f, INK, 700, 0, 276f)
            brush.text(c, 186f, 392f, "装好再回来同步", 23f, SUB, 400, 0, 240f)
            return
        }
        if (ready == Ready.YES) {
            Pet.draw(c, Mood.LISTEN, 102f, 165f, 6f, frame, hop)
            brush.box(c, 28f, 164f, 316f, 118f, 34f, PINK)
            brush.text(c, 186f, 218f, "等手机靠近", 38f, DARK, 700, 0, 276f)
            brush.text(c, 186f, 258f, "咕嘎设置 › 同步到手表", 26f, DARK, 500, 0, 276f)
            brush.box(c, 76f, 302f, 220f, 62f, 31f, SURFACE)
            brush.text(c, 186f, 342f, "手机没装咕嘎？", 27f, INK, 600, 0, 196f)
            return
        }
        Pet.draw(c, Mood.SLEEP, 102f, 185f, 6f, frame, hop)
        when (ready) {
            Ready.OFF -> notice(c, 184f, SURFACE, INK, "蓝牙没打开", "打开后才能收课表", "打开蓝牙")
            Ready.DENIED -> notice(c, 184f, SURFACE, INK, "还差一个权限", "允许后才能收课表", "去允许")
            else -> notice(c, 184f, SURFACE, INK, "没有蓝牙", "这块表收不了课表")
        }
    }

    private fun asking(c: Canvas, r: Pairing.Request) {
        val blue = pastel("#448aff")
        val phone = r.phone.ifEmpty { "一台手机" }
        if (r.code == null) {
            Pet.draw(c, Mood.WAIT, 102f, 177f, 6f, frame, hop)
            brush.box(c, 28f, 176f, 316f, 118f, 34f, blue)
            brush.text(c, 186f, 230f, phone, 36f, DARK, 700, 0, 276f)
            brush.text(c, 186f, 270f, "想把课表传过来", 26f, DARK, 500, 0, 276f)
            brush.box(c, 40f, 310f, 140f, 66f, 33f, SURFACE)
            brush.text(c, 110f, 353f, "拒绝", 29f, INK, 600, 0)
            brush.box(c, 192f, 310f, 140f, 66f, 33f, PINK)
            brush.text(c, 262f, 353f, "同意", 29f, DARK, 700, 0)
            return
        }
        brush.edge(c, 1f, blue)
        Pet.draw(c, Mood.WAIT, 130f, 122f, 4f, frame, hop)
        brush.box(c, 28f, 121f, 316f, 150f, 34f, blue)
        r.code.forEachIndexed { i, digit -> brush.text(c, 84f + i * 68, 222f, digit.toString(), 72f, DARK, 700, 0) }
        brush.text(c, 186f, 316f, "在手机上输入", 30f, INK, 600, 0, 276f)
        brush.text(c, 186f, 354f, phone, 23f, SUB, 400, 0, 270f)
    }

    private fun manage(c: Canvas) {
        Pet.draw(c, Mood.LISTEN, 102f, 177f, 6f, frame, hop)
        brush.box(c, 28f, 176f, 316f, 118f, 34f, SURFACE)
        brush.text(c, 186f, 230f, paired?.ifEmpty { "一台手机" }.orEmpty(), 34f, INK, 700, 0, 276f)
        brush.text(c, 186f, 270f, "可以往这里传课表", 25f, SUB, 400, 0, 276f)
        brush.box(c, 40f, 310f, 140f, 66f, 33f, SURFACE)
        brush.text(c, 110f, 353f, "断开", 29f, 0xFFFFA8A0.toInt(), 600, 0)
        brush.box(c, 192f, 310f, 140f, 66f, 33f, PINK)
        brush.text(c, 262f, 353f, "返回", 29f, DARK, 700, 0)
    }

    private fun greeting(c: Canvas, s: Schedule, now: LocalDateTime) {
        val minute = now.hour * 60 + now.minute
        val left = s.on(now.toLocalDate()).count { it.end > minute }
        brush.edge(c, 1f, GREEN)
        Pet.draw(c, Mood.HAPPY, 88f, 221f, 7f, frame, hop)
        notice(c, 220f, GREEN, DARK, "收到课表啦", if (left > 0) "今天还有 $left 节课" else "今天没有课了")
    }

    private fun notice(c: Canvas, y: Float, fill: Int, ink: Int, title: String, detail: String, button: String? = null) {
        brush.box(c, 28f, y, 316f, 118f, 34f, fill)
        brush.text(c, 186f, y + 54, title, 38f, ink, 700, 0, 276f)
        brush.text(c, 186f, y + 94, detail, 26f, if (ink == INK) SUB else ink, 500, 0, 276f)
        if (button == null) return
        brush.box(c, 96f, y + 132, 180f, 62f, 31f, pastel("#448aff"))
        brush.text(c, 186f, y + 173, button, 28f, DARK, 700, 0)
    }

    /** 整屏是画出来的，给读屏一句话说明当前内容。 */
    fun describe() {
        val now = clock()
        contentDescription = request?.let { r ->
            if (r.code == null) "${r.phone} 想把课表传过来，左边拒绝，右边同意"
            else "在手机上输入 ${r.code.toList().joinToString(" ")}"
        } ?: (if (schedule != null && page == ABOUT) telling() else null) ?: when (val m = schedule?.moment(now)) {
            is Moment.Before -> "${m.wait} 分钟后，${m.course.place}，${m.course.name}"
            is Moment.During -> "正在上${m.course.name}，还有 ${m.left} 分钟下课"
            is Moment.Free -> if (m.hadClass) "今天的课都上完了" else "今天没有课"
            else -> if (scanning) "官网二维码，用手机扫码下载咕嘎" else when (ready) {
                Ready.YES -> "等手机靠近。在手机咕嘎的设置里打开同步到手表。手机没装咕嘎，点屏幕下方扫码下载"
                Ready.OFF -> "蓝牙没打开"
                Ready.DENIED -> "还差蓝牙权限"
                Ready.NONE -> "这块表没有蓝牙"
            }
        }
    }

    private fun telling(): String = when (val u = update) {
        is Updates.State.Checking -> "正在检查更新"
        is Updates.State.Loading -> "正在下载新版"
        is Updates.State.Asking -> "请在系统界面上点安装"
        is Updates.State.Failed -> "${u.title}，${u.detail}。点屏幕下方重试"
        is Updates.State.Fresh -> "有新版 ${u.info.version}：${u.info.notes.joinToString("，")}。点屏幕下方" + if (reading) "更新" else "查看"
        is Updates.State.Latest -> "已经是最新版 $version" + if (reading) "：${notes.joinToString("，")}" else ""
        else -> "咕嘎手表版 $version，点屏幕下方检查更新"
    }

    // ───────── 操作 ─────────

    /** 按日期查看时返回今天页；已在主界面则交回系统退出。 */
    fun back(): Boolean {
        if (request != null) { Pairing.reject(); return true }
        if (managing) { managing = false; invalidate(); return true }
        if (scanning) { scanning = false; return true }
        if (picked != null) { picked = null; stopScroll(); invalidate(); return true }
        if (sheet) {
            // 下载中不能停，等几秒就好；看更新内容时只是合上。
            if (reading) open(false) else if (update !is Updates.State.Loading) Updates.reset()
            return true
        }
        if (page != 0) { go(0); return true }
        return false
    }

    fun show(index: Int, day: LocalDate? = null) { page = index.coerceIn(0, ABOUT); picked = day; invalidate() }

    private fun go(to: Int) {
        val target = to.coerceIn(0, ABOUT)
        offset += (target - page) * DW
        page = target
        if (page != ABOUT) Updates.leave()
        describe()
        stopScroll()
        settle?.cancel()
        settle = ValueAnimator.ofFloat(offset, 0f).apply {
            duration = 220
            interpolator = DecelerateInterpolator()
            addUpdateListener { offset = it.animatedValue as Float; invalidate() }
            start()
        }
    }

    private fun stopScroll() { scroller.forceFinished(true) }
    private fun moveTo(y: Float) { scroll[slot] = y.coerceIn(0f, height[slot]); invalidate() }

    private fun pick(day: LocalDate) {
        picked = day
        scroll[DAY] = 0f
        stopScroll()
        jump()
    }

    private val gestures = GestureDetector(context, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent): Boolean {
            stopScroll()
            sideways = null
            return true
        }

        override fun onScroll(a: MotionEvent?, b: MotionEvent, x: Float, y: Float): Boolean {
            if (schedule == null || request != null || managing) return true
            val side = sideways ?: (abs(x) > abs(y)).also { sideways = it }
            if (!side) moveTo(scroll[slot] + distance(y))
            else if (picked == null && !sheet) {
                settle?.cancel()
                val next = offset - distance(x)
                // 首尾页外侧只给一点阻尼。
                offset = if ((page == 0 && next > 0) || (page == ABOUT && next < 0)) offset - distance(x) * .25f else next
                invalidate()
            }
            return true
        }

        override fun onFling(a: MotionEvent?, b: MotionEvent, vx: Float, vy: Float): Boolean {
            if (scanning) { if (vx > abs(vy)) scanning = false; return true }
            if (schedule == null || request != null || managing) return true
            if (sideways == true) {
                val step = if (vx < 0) 1 else -1
                val day = picked
                when {
                    day != null -> pick(day.plusWeeks(step.toLong()))
                    sheet -> if (step < 0) back()
                    // 关掉了系统的右滑退出来翻页，在第一页右滑仍按手表习惯退出。
                    page == 0 && step < 0 -> exit()
                    else -> go(page + step)
                }
            } else {
                scroller.fling(0, scroll[slot].roundToInt(), 0, distance(-vy).roundToInt(), 0, 0, 0, height[slot].roundToInt())
                invalidate()
            }
            return true
        }

        override fun onLongPress(e: MotionEvent) {
            if (paired == null || request != null || receiving != null || scanning) return
            performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
            managing = true
            jump()
        }

        override fun onSingleTapUp(e: MotionEvent): Boolean {
            tap(dx(e.x), dy(e.y))
            return true
        }
    })

    private fun tap(x: Float, y: Float) {
        performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        val asked = request
        if (asked != null) {
            if (asked.code == null && y > 300) if (x < 186) Pairing.reject() else Pairing.accept()
            return
        }
        if (managing) {
            if (y > 300) { if (x < 186) forget(); managing = false }
            jump()
            return
        }
        if (schedule == null) {
            if (scanning) scanning = false
            else if (receiving == null && y > 300) { if (ready == Ready.YES) scanning = true else retry() }
            jump()
            return
        }
        val day = picked
        if (day != null) {
            if (y < 78) { back(); return }
            if (y < 168) {
                val i = ((x - 32) / 44).toInt().coerceIn(0, 6)
                pick(day.minusDays(day.dayOfWeek.value - 1L).plusDays(i.toLong()))
                return
            }
        } else if (page == ABOUT) {
            tapAbout(y)
            return
        } else if (page == 1 && y - (if (y < 78) 0f else -scroll[1]) < 170 && x < 210) {
            pick(clock().toLocalDate())
            return
        }
        jump()
    }

    override fun onTouchEvent(e: MotionEvent): Boolean {
        val used = gestures.onTouchEvent(e)
        if ((e.actionMasked == MotionEvent.ACTION_UP || e.actionMasked == MotionEvent.ACTION_CANCEL) &&
            offset != 0f && settle?.isRunning != true) {
            go(if (offset < -DW / 3) page + 1 else if (offset > DW / 3) page - 1 else page)
        }
        return used
    }

    /** 旋转表冠滚动列表。 */
    override fun onGenericMotionEvent(e: MotionEvent): Boolean {
        if (e.action != MotionEvent.ACTION_SCROLL) return super.onGenericMotionEvent(e)
        val axis = if (e.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)) MotionEvent.AXIS_SCROLL else MotionEvent.AXIS_VSCROLL
        moveTo(scroll[slot] - e.getAxisValue(axis) * 40)
        return true
    }

    private companion object {
        const val ABOUT = 3
        const val DAY = 4
        const val READING = 5
    }
}
