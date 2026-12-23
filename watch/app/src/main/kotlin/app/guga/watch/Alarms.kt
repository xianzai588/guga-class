package app.guga.watch

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.os.Build
import android.util.Log

/** 一次只定最近的一个闹钟，响过再定下一个；课表更新、开机、改时间都重算。 */
object Alarms {
    const val RING = "app.guga.watch.RING"
    const val SNOOZE = "app.guga.watch.SNOOZE"
    private const val CHANNEL = "alert"
    const val ID = 2

    /** 错过太久的提醒不补，比如关机一整天后开机。 */
    private const val LATE = 5 * 60_000L

    private fun intent(c: Context, action: String, time: Long = 0) = PendingIntent.getBroadcast(c, 0,
        Intent(c, AlarmReceiver::class.java).setAction(action).putExtra("time", time),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    /**
     * 用闹铃专用的接口。OPPO Watch 2 息屏时禁止第三方应用定唤醒闹钟，这里定了也可能等到亮屏才响，
     * 所以手机在附近时由手机来叫（[called]），这个闹钟兜底。没有精确闹钟权限的新系统退回非精确。
     */
    private fun set(c: Context, at: Long, target: PendingIntent) {
        val manager = c.getSystemService(AlarmManager::class.java)
        if (Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()) {
            val open = PendingIntent.getActivity(c, 2, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            manager.setAlarmClock(AlarmManager.AlarmClockInfo(at, open), target)
        } else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, target)
    }

    private fun prefs(c: Context) = c.getSharedPreferences("alarms", Context.MODE_PRIVATE)

    fun next(c: Context) {
        val manager = c.getSystemService(AlarmManager::class.java)
        val s = Store.load(c)
        val rung = prefs(c).getLong("rung", 0)
        val now = System.currentTimeMillis()
        // 系统时间被往回调时，记录会落在未来，不能让它挡住后面的提醒。
        val from = maxOf(now - LATE, if (rung <= now) rung else 0)
        val r = if (s?.remind == true) s.reminders.firstOrNull { it.time > from } else null
        if (r == null) manager.cancel(intent(c, RING)) else set(c, r.time, intent(c, RING, r.time))
    }

    fun snooze(c: Context, r: Reminder) = set(c, System.currentTimeMillis() + 5 * 60_000, intent(c, SNOOZE, r.time))

    fun ring(c: Context, time: Long, again: Boolean) {
        val s = Store.load(c) ?: return
        val now = System.currentTimeMillis()
        val r = s.reminders.firstOrNull { it.time == time }
        if (!again) prefs(c).edit().putLong("rung", time).apply()
        // 等闹钟的这段时间课表可能改了、开关可能关了。
        if (r != null && s.remind && (again || now - r.time <= LATE) && (r.start <= 0 || r.start > now)) show(c, r)
        next(c)
    }

    /** 手机到点来叫。自己的闹钟已经响过就不再响；不认识这条提醒时返回 false，手机会改为转发通知。 */
    fun called(c: Context, time: Long): Boolean {
        if (time == 0L) {
            show(c, Reminder(0, 0, "测试提醒", "上课前就这样叫你", "#448aff"))
            return true
        }
        val s = Store.load(c) ?: return false
        if (!s.remind || s.reminders.none { it.time == time }) return false
        if (prefs(c).getLong("rung", 0) != time) ring(c, time, again = false)
        return true
    }

    private fun show(c: Context, r: Reminder) {
        val open = AlertActivity.intent(c, r)
        val manager = c.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "课前提醒", NotificationManager.IMPORTANCE_HIGH).apply {
            enableVibration(true)
            vibrationPattern = PATTERN
            setSound(null, null as AudioAttributes?)
        })
        val target = PendingIntent.getActivity(c, 1, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val now = System.currentTimeMillis()
        manager.notify(ID, Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_guga_paw)
            .setContentTitle(r.title).setContentText(r.body)
            .setCategory(Notification.CATEGORY_ALARM).setLocalOnly(true).setAutoCancel(true)
            .setContentIntent(target).setFullScreenIntent(target, true)
            .apply { if (r.start > now) setTimeoutAfter(r.start - now) }
            .build())
        // Android 9 及以下允许后台直接打开页面，比等系统决定要不要全屏更可靠；
        // 新系统上由全屏通知负责，这里会被静默忽略。
        try { c.startActivity(open) } catch (e: RuntimeException) { Log.w("GugaAlarm", "没能直接打开提醒页", e) }
    }

    private val PATTERN = longArrayOf(0, 180, 120, 180, 500, 180, 120, 320)
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        val time = intent.getLongExtra("time", 0)
        when (intent.action) {
            Alarms.RING -> Alarms.ring(c, time, again = false)
            Alarms.SNOOZE -> Alarms.ring(c, time, again = true)
            else -> {
                Alarms.next(c)
                LinkService.start(c)
            }
        }
    }
}
