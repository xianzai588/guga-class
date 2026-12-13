package app.guga.schedule

import android.app.NotificationManager
import android.content.Context
import android.graphics.Color
import org.json.JSONObject
import java.util.Calendar

/**
 * 开发者模式「通知预览」：不用等到上课，直接把课前提醒和常驻卡片的各个状态发到通知栏看样子。
 * 用自己的通知 ID，不碰前台服务和真实提醒；课程取课表里最近的一节，课表为空时用示例课。
 */
object NotifyPreview {
    private const val REMINDER_ID = 0x7E58
    private const val CARD_ID = 0x6E44
    private const val MINUTE = 60_000L

    private data class Sample(val name: String, val location: String, val teacher: String, val color: Int)

    /** 课表里从今天起最近的一节课；只用来填预览文字。 */
    private fun sample(c: Context): Sample {
        val days = ScheduleSystem.snapshot(c).optJSONObject("days")
        val today = ScheduleSystem.dateKey(Calendar.getInstance(ScheduleSystem.ZONE))
        val course: JSONObject? = days?.keys()?.asSequence()?.filter { it >= today }?.sorted()
            ?.firstNotNullOfOrNull { days.optJSONArray(it)?.optJSONObject(0) }
        val color = runCatching { Color.parseColor(course?.optString("color")) }.getOrDefault(Color.parseColor("#4C7DF0"))
        return if (course == null || course.optString("name").isBlank()) Sample("高等数学", "教一-305", "张老师", color)
        else Sample(course.optString("name"), course.optString("location"), course.optString("teacher"), color)
    }

    private fun clock(at: Long) = Calendar.getInstance(ScheduleSystem.ZONE).apply { timeInMillis = at }
        .let { "%02d:%02d".format(it.get(Calendar.HOUR_OF_DAY), it.get(Calendar.MINUTE)) }

    fun show(c: Context, kind: String) {
        val s = sample(c)
        val now = System.currentTimeMillis()
        val manager = c.getSystemService(NotificationManager::class.java)
        when (kind) {
            // 课前提醒：10 分钟后上课，和真实提醒走同一个构造函数。
            "reminder" -> {
                val start = (now / MINUTE + 10) * MINUTE
                val title = listOf("${clock(start)} ${s.name}", s.location).filter { it.isNotBlank() }.joinToString(" · ")
                val body = (listOf(s.teacher).filter { it.isNotBlank() } + "第1-2节").joinToString(" · ")
                ScheduleSystem.preview(c, REMINDER_ID, title, body, start, s.color)
            }
            "clear" -> {
                manager.cancel(REMINDER_ID)
                manager.cancel(CARD_ID)
            }
            "soon_progress" -> manager.notify(CARD_ID, NextClass.notification(c, card(c, "soon", s), progressStyle = true))
            else -> manager.notify(CARD_ID, NextClass.notification(c, card(c, kind, s)))
        }
    }

    /** 按 [kind] 编一天的课，交给真实的 [NextClass.card]：预览和实际显示走同一套文案与进度逻辑。 */
    private fun card(c: Context, kind: String, s: Sample): NextClass.Card {
        val now = Calendar.getInstance(ScheduleSystem.ZONE)
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        val hex = "#%06X".format(s.color and 0xFFFFFF)
        fun hm(m: Int) = "%02d:%02d".format(m / 60 % 24, m % 60)
        // 一节大课 95 分钟：两小节 45 分钟加课间 5 分钟。
        fun course(name: String, start: Int, location: String = s.location, teacher: String = s.teacher) = JSONObject()
            .put("name", name).put("start", hm(start)).put("end", hm(start + 95))
            .put("location", location).put("teacher", teacher).put("color", hex)
        val today = when (kind) {
            "soon" -> listOf(course(s.name, minute + 10), course("大学英语", minute + 135, "教二-201", "李老师"))
            "ongoing" -> listOf(course(s.name, minute - 30), course("大学英语", minute + 95, "教二-201", "李老师"))
            "break" -> listOf(course("大学英语", minute - 105, "教二-201", "李老师"), course(s.name, minute + 25))
            "done" -> listOf(course(s.name, minute - 150))
            else -> listOf(course(s.name, minute + 145), course("大学英语", minute + 270, "教二-201", "李老师"))
        }
        return NextClass.card(c, now, today)
    }
}
