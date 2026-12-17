package app.guga.schedule

import android.app.Notification
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.BackgroundColorSpan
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

    @Test fun countdownStaysNeutralAcrossThemesAndKeepsPrivateLockScreen() {
        val now = System.currentTimeMillis()
        val live = NextClass.Live(now - 1_800_000, now + 3_870_000, true, "21:10 下课")
        val card = NextClass.Card(live.chip, "大学外语3 · A-408\n后续课程", now + 60_000, live,
            publicTitle = "上课中", publicText = "还剩 64 分钟")
        val badgeColors = mutableListOf<Int>()
        for (mode in listOf(Configuration.UI_MODE_NIGHT_NO, Configuration.UI_MODE_NIGHT_YES)) {
            val c = context.createConfigurationContext(Configuration().apply { uiMode = mode })
            val notification = NextClass.notification(c, card)
            assertEquals(live.chip, notification.extras.getCharSequence(Notification.EXTRA_TITLE).toString())
            assertEquals("大学外语3 · A-408", notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
            assertEquals("还剩 64 分钟", notification.publicVersion.extras.getCharSequence(Notification.EXTRA_TEXT).toString())
            assertEquals(Notification.VISIBILITY_PRIVATE, notification.visibility)
            if (Build.VERSION.SDK_INT >= 36 && Build.MANUFACTURER.lowercase() in listOf("xiaomi", "redmi", "poco")) {
                for (key in listOf(Notification.EXTRA_TITLE, Notification.EXTRA_TEXT)) {
                    val text = notification.extras.getCharSequence(key) as Spanned
                    assertEquals(Color.WHITE, text.getSpans(0, text.length, ForegroundColorSpan::class.java).single().foregroundColor)
                    assertTrue(text.getSpans(0, text.length, BackgroundColorSpan::class.java).isEmpty())
                }
            }
            if (Build.VERSION.SDK_INT >= 36) {
                assertTrue(notification.hasPromotableCharacteristics())
                assertTrue(notification.extras.getBoolean("android.requestPromotedOngoing"))
            }
            for (version in listOf(notification, notification.publicVersion)) {
                val bitmap = (version.getLargeIcon().loadDrawable(c) as BitmapDrawable).bitmap
                val sample = bitmap.getPixel(bitmap.width / 2, bitmap.height / 3)
                assertEquals(255, Color.alpha(sample))
                badgeColors += sample
                assertTrue(Color.luminance(sample) in 0.025f..0.1f)
                assertTrue(listOf(Color.red(sample), Color.green(sample), Color.blue(sample)).let { it.max() - it.min() } < 16)
                val centerX = bitmap.width / 2
                val centerY = (bitmap.height * 0.585f).toInt()
                val pixels = (centerX - bitmap.width / 4..centerX + bitmap.width / 4).flatMap { x ->
                    (centerY - bitmap.height / 5..centerY).map { y -> bitmap.getPixel(x, y) }
                }
                assertTrue(pixels.any { it == Color.WHITE })
            }
            if (InstrumentationRegistry.getArguments().getString("capture") == "true") inst.runOnMainSync {
                val view = Notification.Builder.recoverBuilder(c, notification).createContentView().apply(c, FrameLayout(c))
                val width = (380 * c.resources.displayMetrics.density).toInt()
                view.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
                view.layout(0, 0, view.measuredWidth, view.measuredHeight)
                val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
                view.draw(Canvas(bitmap))
                val name = if (mode == Configuration.UI_MODE_NIGHT_NO) "light" else "dark"
                java.io.File(context.getExternalFilesDir(null), "notification-$name.png").outputStream().use {
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
                val ring = (notification.getLargeIcon().loadDrawable(c) as BitmapDrawable).bitmap
                java.io.File(context.getExternalFilesDir(null), "countdown-$name.png").outputStream().use {
                    ring.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
                if (mode == (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) &&
                    InstrumentationRegistry.getArguments().getString("publish") == "true") {
                    context.getSystemService(android.app.NotificationManager::class.java).notify(0x6E44, notification)
                }
            }
        }
        assertEquals(1, badgeColors.distinct().size)
    }

    @Test fun ordinaryCardsKeepSystemTextAndNoCountdown() {
        val card = NextClass.Card("今天没有课", "接下来两周没有课", System.currentTimeMillis() + 60_000)
        val notification = NextClass.notification(context, card)
        assertNull(notification.getLargeIcon())
        assertFalse(notification.extras.getCharSequence(Notification.EXTRA_TITLE) is Spanned)
        assertEquals(card.text, notification.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString())
        assertFalse(notification.extras.getBoolean("android.requestPromotedOngoing"))
    }
}
