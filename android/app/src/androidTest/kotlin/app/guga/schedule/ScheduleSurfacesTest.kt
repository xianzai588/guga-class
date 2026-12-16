package app.guga.schedule

import android.app.Notification
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.Calendar

@RunWith(AndroidJUnit4::class)
class ScheduleSurfacesTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val context = inst.targetContext
    private val data = JSONObject("""
        {"monday":"2026-12-14","weeks":18,
         "days":{"2026-12-16":[{"name":"物理","start":"08:00","end":"09:40"}]},
         "exams":[{"name":"代数","date":"2026-12-19","start":"10:00","end":"12:00"},
                  {"name":"力学","date":"2026-12-16","start":"09:00","end":"10:30"}]}
    """)

    private fun checkWidget(widget: ScheduleWidget, now: Calendar, title: String, vararg expected: String) {
        val view = widget.render(context, data, now, 164).apply(context, FrameLayout(context))
        assertEquals(title, view.findViewById<TextView>(R.id.heading).text)
        val list = view.findViewById<LinearLayout>(R.id.list)
        val names = (0 until list.childCount).map { list.getChildAt(it).findViewById<TextView>(R.id.name).text }
        assertEquals(expected.toList(), names)
        assertEquals(expected.isEmpty(), view.findViewById<View>(R.id.empty).visibility == View.VISIBLE)
    }

    @Test fun widgetsStaySeparateAtTheEndOfClassAndExam() = inst.runOnMainSync {
        val now = Calendar.getInstance(ScheduleSystem.ZONE)
        for (widget in listOf(CourseWidget(), CourseWidgetSmall())) {
            now.set(2026, 11, 16, 9, 30)
            checkWidget(widget, now, "今日课表", "物理")
            now.set(2026, 11, 16, 9, 40)
            checkWidget(widget, now, "今日课表")
            now.add(Calendar.DAY_OF_MONTH, 1)
            checkWidget(widget, now, "今日课表")
        }
        for (widget in listOf(ExamWidget(), ExamWidgetSmall())) {
            now.set(2026, 11, 16, 9, 30)
            checkWidget(widget, now, "近期考试", "力学", "代数")
            now.set(2026, 11, 16, 10, 30)
            checkWidget(widget, now, "近期考试", "代数")
            val exams = data.remove("exams")
            now.set(2026, 11, 16, 9, 30)
            checkWidget(widget, now, "近期考试")
            data.put("exams", exams)
        }
    }

    @Test fun bothThemesKeepTheDarkCountdownAndPrivateLockScreen() {
        val now = System.currentTimeMillis()
        val live = NextClass.Live(now - 1_800_000, now + 3_870_000, true, "21:10 下课")
        val card = NextClass.Card(live.chip, "大学外语3 · A-408\n后续课程", now + 60_000, live,
            publicTitle = "上课中", publicText = "还剩 64 分钟")
        for (mode in listOf(Configuration.UI_MODE_NIGHT_NO, Configuration.UI_MODE_NIGHT_YES)) {
            val c = context.createConfigurationContext(Configuration().apply { uiMode = mode })
            val notification = NextClass.notification(c, card)
            assertEquals(live.chip, notification.extras.getCharSequence(Notification.EXTRA_TITLE).toString())
            assertEquals("大学外语3 · A-408", notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
            assertEquals("还剩 64 分钟", notification.publicVersion.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
            assertEquals(Notification.VISIBILITY_PRIVATE, notification.visibility)
            if (Build.VERSION.SDK_INT >= 36) {
                assertTrue(notification.hasPromotableCharacteristics())
                assertTrue(notification.extras.getBoolean("android.requestPromotedOngoing"))
            }
            for (version in listOf(notification, notification.publicVersion)) {
                val bitmap = (version.getLargeIcon().loadDrawable(c) as BitmapDrawable).bitmap
                val sample = bitmap.getPixel(bitmap.width / 2, bitmap.height / 3)
                assertEquals(255, Color.alpha(sample))
                assertTrue(Color.luminance(sample) < 0.1f)
            }
        }
    }
}
