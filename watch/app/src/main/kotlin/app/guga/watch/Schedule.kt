package app.guga.watch

import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** 学校墙上时钟，和手机端一致。 */
val ZONE: ZoneId = ZoneId.of("Asia/Shanghai")

/** 课前这么多分钟起，屏幕边框开始倒数，与手机端实时更新的提前量相同。 */
const val LEAD = 15

data class Course(
    val name: String, val startText: String, val endText: String,
    val place: String, val teacher: String, val color: String,
) {
    /** 作息缺这一节时手机只给「第 3 节」，这时没有钟点。 */
    val start: Int? = minuteOf(startText)
    val end: Int = minuteOf(endText) ?: start ?: (24 * 60)
}

data class Exam(
    val name: String, val date: LocalDate, val start: String, val end: String,
    val place: String, val seat: String, val color: String,
)

data class Reminder(val time: Long, val start: Long, val title: String, val body: String, val color: String)

fun minuteOf(clock: String): Int? {
    val parts = clock.split(":")
    if (parts.size != 2) return null
    val h = parts[0].trim().toIntOrNull() ?: return null
    val m = parts[1].trim().toIntOrNull() ?: return null
    return h * 60 + m
}

/** 主屏此刻该说的事。 */
sealed class Moment {
    data class Before(val course: Course, val wait: Int) : Moment()
    data class During(val course: Course, val left: Int, val progress: Float, val next: Course?) : Moment()
    /** 今天没有课，或都上完了；[next] 是两周内的下一节。 */
    data class Free(val hadClass: Boolean, val next: Pair<LocalDate, Course>?) : Moment()
}

/** 手机发来的整学期课表，格式见手机端 lib/platform/projection.dart。 */
class Schedule(json: String) {
    private val root = JSONObject(json)
    val monday: LocalDate = LocalDate.parse(root.getString("monday"))
    val weeks: Int = root.optInt("weeks", 0)
    val remind: Boolean = root.optBoolean("watchRemind", true)
    private val days: Map<String, List<Course>> = root.getJSONObject("days").let { all ->
        all.keys().asSequence().associateWith { key ->
            val list = all.getJSONArray(key)
            (0 until list.length()).map { i ->
                val o = list.getJSONObject(i)
                Course(o.optString("name"), o.optString("start"), o.optString("end"),
                    o.optString("location").trim(), o.optString("teacher").trim(), o.optString("color"))
            }.sortedBy { it.start ?: (24 * 60) }
        }
    }
    private val exams: List<Exam> = root.optJSONArray("exams").let { list ->
        (0 until (list?.length() ?: 0)).mapNotNull { i ->
            val o = list!!.getJSONObject(i)
            val date = runCatching { LocalDate.parse(o.optString("date")) }.getOrNull() ?: return@mapNotNull null
            Exam(o.optString("name"), date, o.optString("start"), o.optString("end"),
                o.optString("location").trim(), o.optString("seat").trim(), o.optString("color"))
        }.sortedWith(compareBy({ it.date }, { minuteOf(it.start) ?: 0 }))
    }
    val reminders: List<Reminder> = root.optJSONArray("reminders").let { list ->
        (0 until (list?.length() ?: 0)).map { i ->
            val o = list!!.getJSONObject(i)
            Reminder(o.getLong("time"), o.optLong("start"), o.optString("title"), o.optString("body"), o.optString("color"))
        }.sortedBy { it.time }
    }

    fun on(date: LocalDate): List<Course> = days[date.toString()].orEmpty()

    /** 第几周，不在学期内为空。 */
    fun week(date: LocalDate): Int? {
        val d = ChronoUnit.DAYS.between(monday, date)
        return if (d < 0) null else (d / 7 + 1).toInt().takeIf { it <= weeks }
    }

    fun moment(now: LocalDateTime): Moment {
        val today = on(now.toLocalDate())
        val minute = now.hour * 60 + now.minute
        val current = today.firstOrNull { (it.start ?: Int.MAX_VALUE) <= minute && it.end > minute }
        if (current != null) {
            val s = current.start!!
            val passed = (minute - s) + now.second / 60f
            return Moment.During(current, current.end - minute, passed / (current.end - s),
                today.firstOrNull { (it.start ?: -1) >= current.end })
        }
        today.firstOrNull { (it.start ?: -1) > minute }?.let { return Moment.Before(it, it.start!! - minute) }
        val next = (1L..14L).firstNotNullOfOrNull { d ->
            val date = now.toLocalDate().plusDays(d)
            on(date).firstOrNull()?.let { date to it }
        }
        return Moment.Free(today.isNotEmpty(), next)
    }

    /** 没考完的考试与剩余天数。 */
    fun upcomingExams(now: LocalDateTime): List<Pair<Exam, Int>> {
        val minute = now.hour * 60 + now.minute
        return exams.mapNotNull { e ->
            val left = ChronoUnit.DAYS.between(now.toLocalDate(), e.date).toInt()
            val over = left == 0 && (minuteOf(e.end) ?: minuteOf(e.start) ?: (24 * 60)) <= minute
            if (left < 0 || over) null else e to left
        }
    }

    /** 提醒对应的课，用来显示教室；课名对不上时退回提醒自带的文字。 */
    fun courseOf(r: Reminder): Course? {
        if (r.start <= 0) return null
        val at = LocalDateTime.ofInstant(Instant.ofEpochMilli(r.start), ZONE)
        val same = on(at.toLocalDate()).filter { it.start == at.hour * 60 + at.minute }
        return same.firstOrNull { it.name in r.title || it.name in r.body } ?: same.singleOrNull()
    }
}
