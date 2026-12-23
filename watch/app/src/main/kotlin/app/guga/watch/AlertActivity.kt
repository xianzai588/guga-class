package app.guga.watch

import android.app.Activity
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.os.Build
import android.os.Bundle
import android.view.MotionEvent
import android.view.WindowManager

/** 课前提醒的整屏页。震动由通知负责；到上课时自己关掉。 */
class AlertActivity : Activity() {
    private lateinit var view: AlertView
    private val close = Runnable { finish() }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        else @Suppress("DEPRECATION") window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        view = AlertView(this)
        setContentView(view)
        show(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        show(intent)
    }

    override fun onResume() { super.onResume(); view.run(true) }
    override fun onPause() { view.run(false); super.onPause() }
    override fun onDestroy() { view.removeCallbacks(close); super.onDestroy() }

    private fun show(intent: Intent) {
        val r = Reminder(intent.getLongExtra("time", 0), intent.getLongExtra("start", 0),
            intent.getStringExtra("title").orEmpty(), intent.getStringExtra("body").orEmpty(), intent.getStringExtra("color").orEmpty())
        view.bind(r, Store.load(this)?.courseOf(r))
        view.removeCallbacks(close)
        if (r.start > 0) view.postDelayed(close, (r.start - System.currentTimeMillis()).coerceAtLeast(0))
        view.done = { later ->
            getSystemService(NotificationManager::class.java).cancel(Alarms.ID)
            if (later) Alarms.snooze(this, r)
            finish()
        }
    }

    companion object {
        fun intent(c: Context, r: Reminder): Intent = Intent(c, AlertActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra("time", r.time).putExtra("start", r.start)
            .putExtra("title", r.title).putExtra("body", r.body).putExtra("color", r.color)
    }
}

class AlertView(context: Context) : Face(context) {
    var done: (Boolean) -> Unit = {}
    private var reminder: Reminder? = null
    private var course: Course? = null

    fun bind(r: Reminder, c: Course?) {
        reminder = r
        course = c
        contentDescription = "${r.title}，${r.body}"
        invalidate()
    }

    private fun left(r: Reminder) = ((r.start - System.currentTimeMillis() + 59_999) / 60_000).toInt()

    /** 五分钟后已经上课了，就不再给「+5」。 */
    private fun canSnooze(r: Reminder) = r.time > 0 && (r.start <= 0 || left(r) > 5)

    override fun paint(c: Canvas) {
        val r = reminder ?: return
        val k = course
        val left = left(r)
        brush.edge(c, 1f, PINK)
        Pet.draw(c, Mood.WAIT, 102f, 177f, 6f, frame, hop)
        brush.box(c, 36f, 176f, 300f, 122f, 34f, pastel(r.color))
        val title = if (k == null) r.title else if (k.place.isEmpty()) k.name else "去 ${k.place}"
        val detail = when {
            k == null -> r.body
            k.place.isEmpty() -> "$left 分钟后上课"
            else -> "${k.name} · $left 分钟后"
        }
        brush.text(c, 186f, 232f, title, 42f, DARK, 700, 0, 264f)
        brush.text(c, 186f, 274f, detail, 25f, DARK, 500, 0, 264f)
        val snooze = canSnooze(r)
        val x = if (snooze) 56f else 86f
        val w = if (snooze) 180f else 200f
        brush.box(c, x, 312f, w, 66f, 33f, PINK)
        brush.text(c, x + w / 2, 355f, "知道了", 30f, DARK, 700, 0)
        if (snooze) {
            brush.box(c, 248f, 312f, 68f, 66f, 33f, SURFACE)
            brush.text(c, 282f, 354f, "+5", 27f, INK, 600, 0)
        }
    }

    override fun onTouchEvent(e: MotionEvent): Boolean {
        if (e.actionMasked == MotionEvent.ACTION_UP) {
            val r = reminder
            if (r != null && dy(e.y) > 300) done(canSnooze(r) && dx(e.x) > 242) else jump()
        }
        return true
    }
}
