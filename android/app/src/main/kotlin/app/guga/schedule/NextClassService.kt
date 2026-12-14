package app.guga.schedule

import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import org.json.JSONObject
import java.util.Calendar

/**
 * 设置页「常驻通知栏」：前台服务挂一条低优先级通知，写着正在上 / 下一节课。
 * 有前台服务的进程系统一般不回收，被杀后按 START_STICKY 重启；开机、换包、每次提醒闹钟到点也会把它拉起来。
 * 真正的课前提醒仍走精确闹钟，这里只是让进程常驻、顺带当一张课程卡片。
 */
class NextClassService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val tick = Runnable { refresh() }

    // Handler 的计时在深度休眠时不走，亮屏、改时间、跨天时补刷一次，免得卡片停在旧课。
    private val wake = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = refresh()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
            addAction(Intent.ACTION_DATE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(wake, filter, RECEIVER_NOT_EXPORTED)
        else registerReceiver(wake, filter)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // 前台服务启动后必须尽快 startForeground，哪怕紧接着就要停。
        refresh()
        if (!NextClass.enabled(this)) {
            NextClass.cancelWatchdog(this)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        refresh()
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        unregisterReceiver(wake)
        super.onDestroy()
    }

    private fun refresh() {
        handler.removeCallbacks(tick)
        val card = NextClass.card(this)
        val notification = NextClass.notification(this, card)
        if (Build.VERSION.SDK_INT >= 34)
            startForeground(NextClass.ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        else startForeground(NextClass.ID, notification)
        val delay = (card.nextChange - System.currentTimeMillis()).coerceIn(1_000L, 6 * 60 * 60 * 1000L)
        handler.postDelayed(tick, delay)
        NextClass.watch(this, card.boundary)
    }
}

object NextClass {
    const val ID = 0x6E43
    private const val CHANNEL = "next_class"

    /** 课前 [LEAD] 分钟到下课这段升级成 Android 16 的实时更新（状态栏胶囊倒计时）。
     *  更早只是「即将到来的日程」，按 Google 的使用准则保持普通常驻卡片。 */
    private const val LEAD = 15

    /** 编译用的 SDK 36 里还没公开这个常量，值取自 API 36.1 的 Notification.EXTRA_REQUEST_PROMOTED_ONGOING。 */
    private const val REQUEST_PROMOTED = "android.requestPromotedOngoing"

    /** 实时更新那段：[start]..[end] 是右侧圆环走的一圈。课前从开始升级的时刻走到上课，上课中从上课走到下课。
     *  [chip] 是状态栏胶囊和超级岛小岛上的短字：课前写去哪个教室，上课中写几点下课。 */
    data class Live(val start: Long, val end: Long, val ongoing: Boolean, val color: Int, val chip: String)

    /** [boundary] 是下一个上课、下课或升级实时更新的时刻；[nextChange] 是进程内刷新，有课的日子每分钟一次。
     *  实时更新只显示 [text] 的第一行，最要紧的放第一行。[publicTitle]/[publicText] 给锁屏，不出现课名和地点。 */
    data class Card(val title: String, val text: String, val nextChange: Long, val live: Live? = null,
                    val boundary: Long = nextChange, val publicTitle: String = title, val publicText: String = "")

    fun enabled(c: Context) = ScheduleSystem.snapshot(c).optBoolean("keepAlive", false)

    const val WATCHDOG = "app.guga.schedule.KEEP_ALIVE"
    private fun watchdog(c: Context) = PendingIntent.getBroadcast(c, ID,
        Intent(c, ReminderReceiver::class.java).setAction(WATCHDOG),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    /** 在下一个换课时刻定一个精确闹钟：服务被系统或清理工具杀掉、又没开课前提醒时，靠它在换课时拉回来；
     *  深度休眠里 Handler 不走，也靠它准点换卡片。精确闹钟回调是系统允许后台起前台服务的场合。 */
    fun watch(c: Context, at: Long) = ScheduleSystem.schedule(c, at, watchdog(c))
    fun cancelWatchdog(c: Context) = c.getSystemService(AlarmManager::class.java).cancel(watchdog(c))

    /** 开关打开就拉起服务、关掉就停；后台拉起被系统拒绝时（如改时间广播）静默放弃，等下次闹钟或打开 App。 */
    fun ensure(c: Context) {
        val intent = Intent(c, NextClassService::class.java)
        if (!enabled(c)) {
            cancelWatchdog(c)
            c.stopService(intent)
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(intent) else c.startService(intent)
        } catch (_: Exception) {
        }
    }

    /** [now]、[today] 可以换掉，开发者模式的「通知预览」用编出来的课走同一套逻辑。 */
    fun card(c: Context, now: Calendar = Calendar.getInstance(ScheduleSystem.ZONE),
             today: List<JSONObject> = ScheduleSystem.todayCourses(c, now)): Card {
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        fun start(o: JSONObject) = ScheduleSystem.minuteOf(o.optString("start"))
        fun span(o: JSONObject) = o.optString("start") + o.optString("end").let { if (it.isEmpty()) "" else "-$it" }
        fun loc(o: JSONObject) = o.optString("location").trim()
        fun teacher(o: JSONObject) = o.optString("teacher").trim()
        fun hm(m: Int) = "%d:%02d".format(m / 60, m % 60)
        fun join(vararg parts: String) = parts.filter { it.isNotBlank() }.joinToString(" · ")
        // 「25 分钟后」「2 小时 5 分后」：卡片每分钟刷新，相对时间不会停在旧值。
        fun rel(m: Int) = when {
            m < 60 -> "$m 分钟后"
            m % 60 == 0 -> "${m / 60} 小时后"
            else -> "${m / 60} 小时 ${m % 60} 分后"
        }

        fun at(m: Int) = (now.clone() as Calendar).apply {
            set(Calendar.HOUR_OF_DAY, m / 60); set(Calendar.MINUTE, m % 60); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        fun color(o: JSONObject) = runCatching { ScheduleSystem.tint(Color.parseColor(o.optString("color"))) }.getOrDefault(Color.GRAY)

        // 下一次要换内容的时刻：今天下一个上课、下课或开始升级成实时更新的时间，没有就明天零点。
        val boundaries = today.flatMap { o -> listOfNotNull(start(o), start(o)?.minus(LEAD), ScheduleSystem.endMinute(o)) }
            .filter { it > minute && it < 24 * 60 }
        val next = (now.clone() as Calendar).apply {
            set(Calendar.SECOND, 1); set(Calendar.MILLISECOND, 0)
            val at = boundaries.minOrNull()
            if (at != null) { set(Calendar.HOUR_OF_DAY, at / 60); set(Calendar.MINUTE, at % 60) }
            else { set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); add(Calendar.DAY_OF_MONTH, 1) }
        }.timeInMillis
        fun lastMinute(target: Long) = target > now.timeInMillis && target - now.timeInMillis <= 60_000
        fun secondsLeft(target: Long) = ((target - now.timeInMillis + 999) / 1_000).coerceAtLeast(0)

        val current = today.firstOrNull { (start(it) ?: Int.MAX_VALUE) <= minute && ScheduleSystem.endMinute(it) > minute }
        if (current != null) {
            val after = today.filter { (start(it) ?: -1) >= ScheduleSystem.endMinute(current) }.minByOrNull { start(it)!! }
            val s = start(current)!!
            val e = ScheduleSystem.endMinute(current)
            val left = e - minute
            // 第一行写要做的事，第二行写哪门课：系统把两行画成一样大，要紧的放前面；剩几分钟写在右侧圆环里。
            val text = listOf(
                join(current.optString("name"), loc(current)),
                teacher(current),
                after?.let { join("之后 ${it.optString("start")} ${it.optString("name")}", loc(it)) } ?: "这是今天最后一节",
            ).filter { it.isNotBlank() }.joinToString("\n")
            val endAt = at(e)
            val seconds = Build.VERSION.SDK_INT >= 36 && lastMinute(endAt)
            val live = if (e > s) Live(at(s), endAt, true, color(current),
                if (seconds) "${secondsLeft(endAt)}秒下课" else "${hm(e)} 下课") else null
            val tick = if (seconds) 1_000L else 60_000L
            return Card("${hm(e)} 下课", text, minOf(next, now.timeInMillis + tick), live, next,
                publicTitle = "上课中 · ${hm(e)} 下课",
                publicText = if (seconds) "还剩 ${secondsLeft(endAt)} 秒" else "还剩 $left 分钟")
        }
        val upcoming = today.filter { (start(it) ?: -1) > minute }.minByOrNull { start(it)!! }
        if (upcoming != null) {
            val left = today.count { ScheduleSystem.endMinute(it) > minute }
            val s = start(upcoming)!!
            val wait = s - minute
            val name = upcoming.optString("name")
            val place = loc(upcoming)
            val rest = if (left > 1) "今天还有 $left 节" else ""
            if (wait <= LEAD) {
                // 课前：标题写去哪上课，第二行写课名；几分钟后上课写在右侧圆环里，胶囊和超级岛写教室。
                val text = listOf(name, join("${hm(s)} 上课", teacher(upcoming), rest))
                    .filter { it.isNotBlank() }.joinToString("\n")
                val startAt = at(s)
                val seconds = Build.VERSION.SDK_INT >= 36 && lastMinute(startAt)
                val live = Live(at(s - LEAD), startAt, false, color(upcoming),
                    if (seconds) "${secondsLeft(startAt)}秒上课"
                    else if (place.isNotEmpty()) "去 $place" else "${hm(s)} 上课")
                val tick = if (seconds) 1_000L else 60_000L
                return Card(if (place.isNotEmpty()) "去 $place 上课" else "$wait 分钟后上课", text,
                    minOf(next, now.timeInMillis + tick), live, next,
                    publicTitle = "${hm(s)} 有课",
                    publicText = if (seconds) "还有 ${secondsLeft(startAt)} 秒" else "还有 $wait 分钟")
            }
            val ended = today.any { ScheduleSystem.endMinute(it) <= minute }
            if (ended && wait <= 60) {
                // 课间：先告诉去哪个教室。
                return Card(if (place.isNotEmpty()) "课间 · 去 $place" else "课间",
                    join("下一节 ${hm(s)} $name", rel(wait)), minOf(next, now.timeInMillis + 60_000L), null, next,
                    publicTitle = "课间", publicText = "下一节 ${hm(s)} · ${rel(wait)}")
            }
            val text = listOf(join(rel(wait), place, rest), join(span(upcoming), teacher(upcoming)))
                .filter { it.isNotBlank() }.joinToString("\n")
            return Card("下一节 ${hm(s)} $name", text, minOf(next, now.timeInMillis + 60_000L), null, next,
                publicTitle = "下一节 ${hm(s)}", publicText = rel(wait))
        }

        val title = if (today.isEmpty()) "今天没有课" else "今天的课都上完啦"
        for (d in 1..14) {
            val day = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, d) }
            val first = ScheduleSystem.todayCourses(c, day).minByOrNull { start(it) ?: Int.MAX_VALUE } ?: continue
            val label = when (d) {
                1 -> "明天"
                2 -> "后天"
                else -> "周" + "日一二三四五六"[day.get(Calendar.DAY_OF_WEEK) - 1] + "（${day.get(Calendar.MONTH) + 1}.${day.get(Calendar.DAY_OF_MONTH)}）"
            }
            return Card(title, join("$label ${first.optString("start")} ${first.optString("name")}", loc(first)), next,
                publicTitle = title, publicText = "$label ${first.optString("start")} 有课")
        }
        return Card(title, "接下来两周没有课", next)
    }

    private fun channelBuilder(c: Context): Notification.Builder = if (Build.VERSION.SDK_INT >= 26) {
        // 低优先级：不响不弹横幅，只在通知栏里挂着。真正的课前提醒走「课前提醒」渠道。
        c.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "常驻课程卡片", NotificationManager.IMPORTANCE_LOW).apply {
                description = "通知栏常驻显示正在上或下一节课，帮助提醒在后台被清理后照常送达"
                setShowBadge(false)
            })
        Notification.Builder(c, CHANNEL)
    } else @Suppress("DEPRECATION") Notification.Builder(c).setPriority(Notification.PRIORITY_LOW)

    /** 右侧圆环：中间显示剩余时间，最后一分钟按秒递减；系统把它当大图标画在卡片右侧。 */
    private fun ring(c: Context, live: Live): Icon {
        val now = System.currentTimeMillis()
        val remaining = (live.end - now).coerceAtLeast(0)
        val seconds = Build.VERSION.SDK_INT >= 36 && remaining in 1..60_000
        val number = if (seconds) ((remaining + 999) / 1_000).toInt().toString()
            else (remaining / 60_000).coerceAtLeast(if (remaining > 0) 1 else 0).toString()
        val done = ((now - live.start).toFloat() / (live.end - live.start).coerceAtLeast(1)).coerceIn(0f, 1f)
        // HyperOS 浅色模式下，锁屏/通知栏卡片是白底，超级岛展开态却是黑底，系统又只会把同一张 largeIcon
        // 同时画在两处：用自带深色圆底的徽章配白字，无论落在白底还是黑底都清晰；深色模式与其他系统无须铺底。
        val night = (c.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        val darkBadge = hyperOs && !night
        val ink = if (hyperOs || night) Color.WHITE else Color.parseColor("#1C1C1E")
        val size = (48 * c.resources.displayMetrics.density).toInt().coerceAtLeast(96)
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        // 系统把大图标贴着卡片顶部放，通知栏里两行字比图标矮时圆环会偏上：圆环画小一点、往下挪，
        // 中心落在两行字中间。超级岛里也是这个位置。
        val stroke = size * 0.075f
        val d = size * 0.82f
        val cx = size / 2f
        val cy = size * 0.585f
        if (darkBadge) {
            val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.parseColor("#EB1C1E26") }
            canvas.drawCircle(cx, cy, d / 2f, disc)
        }
        val box = RectF(cx - d / 2 + stroke / 2, cy - d / 2 + stroke / 2, cx + d / 2 - stroke / 2, cy + d / 2 - stroke / 2)
        val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = stroke; strokeCap = Paint.Cap.ROUND }
        canvas.drawArc(box, 0f, 360f, false, arc.apply { color = (ink and 0x00FFFFFF) or 0x2E000000 })
        if (done > 0f) canvas.drawArc(box, -90f, 360f * done, false, arc.apply { color = live.color })
        // 系统字（小米上是 MiSans）半粗、等宽数字，倒计时跳动时不左右晃。
        val digits = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ink; textAlign = Paint.Align.CENTER; fontFeatureSettings = "tnum"
            typeface = if (Build.VERSION.SDK_INT >= 28) Typeface.create(Typeface.DEFAULT, 600, false) else Typeface.DEFAULT_BOLD
            textSize = size * if (number.length >= 3) 0.23f else 0.29f
        }
        val unit = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = (ink and 0x00FFFFFF) or 0xB3000000.toInt(); textAlign = Paint.Align.CENTER; textSize = size * 0.12f
        }
        canvas.drawText(number, cx, cy + size * 0.03f, digits)
        canvas.drawText(if (seconds) "秒" else "分钟", cx, cy + size * 0.2f, unit)
        return Icon.createWithBitmap(bitmap)
    }

    /** 小米（HyperOS）的超级岛和实时更新卡片照原样画彩色小图标，用 App 头像；
     *  其他系统只取小图标的透明度，彩色图会变成一块白，仍用单色的猫耳课表。 */
    private val hyperOs = Build.MANUFACTURER.lowercase().let { m -> listOf("xiaomi", "redmi", "poco").any(m::contains) }
    private fun smallIcon(c: Context): Icon =
        Icon.createWithResource(c, if (hyperOs) R.mipmap.ic_launcher_main else R.drawable.ic_stat_guga)

    fun notification(c: Context, card: Card, progressStyle: Boolean = false): Notification {
        val builder = channelBuilder(c)
        builder.setSmallIcon(smallIcon(c))
            .setContentTitle(card.title)
            .setContentText(card.text.substringBefore('\n'))
            // 有右侧圆环时只留一行正文，和视频里的卡片一样两行字；平时的卡片展开能看全部。
            .apply { if (card.live == null) setStyle(Notification.BigTextStyle().bigText(card.text)) }
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            // 和课前提醒一样，锁屏不露课名；隐藏内容时显示 [publicVersion]。
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion(c, card))
            .setContentIntent(ScheduleSystem.open(c))
            .apply { if (Build.VERSION.SDK_INT >= 31) setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE) }
        val live = card.live
        if (live != null && Build.VERSION.SDK_INT >= 36) {
            // 实时更新：不能 setColorized、不能自定义视图、渠道不能是 MIN；用户在系统设置里关掉时照常显示为普通通知。
            // 不设 setColor：HyperOS 会拿它给图标铺一块高饱和的圆底，课程色只留在进度条上。
            // 最后一分钟由服务逐秒更新状态栏短字，其余时间用分钟精度的圆环，避免频繁唤醒。
            // 不放副标题：HyperOS 会把副标题插到正文上面，顺序就反了。
            builder.setShortCriticalText(live.chip)
                .addExtras(Bundle().apply { putBoolean(REQUEST_PROMOTED, true) })
            if (progressStyle) {
                val total = ((live.end - live.start) / 60_000).toInt().coerceAtLeast(1)
                val done = ((System.currentTimeMillis() - live.start) / 60_000).toInt().coerceIn(0, total)
                builder.setColor(live.color)
                    .setStyle(
                        Notification.ProgressStyle()
                            .setStyledByProgress(true)
                            .setProgressSegments(listOf(Notification.ProgressStyle.Segment(total).setColor(live.color)))
                            .setProgress(done)
                    )
            }
        }
        if (live != null) builder.setLargeIcon(ring(c, live))
        return builder.build()
    }

    private fun publicVersion(c: Context, card: Card): Notification {
        val builder = channelBuilder(c).setSmallIcon(smallIcon(c)).setOngoing(true).setShowWhen(false)
            .setContentTitle(card.publicTitle)
        if (card.publicText.isNotEmpty()) builder.setContentText(card.publicText)
        val live = card.live
        if (live != null) builder.setLargeIcon(ring(c, live))
        return builder.build()
    }
}
