package app.guga.watch

import android.content.Context
import android.util.AtomicFile
import java.io.File
import java.util.concurrent.CopyOnWriteArraySet

/** 手机发来的课表原样存一份，之后断开手机也能看、能提醒。 */
object Store {
    val listeners = CopyOnWriteArraySet<() -> Unit>()
    @Volatile private var cached: Schedule? = null

    private fun file(c: Context) = AtomicFile(File(c.filesDir, "schedule.json"))

    @Synchronized fun load(c: Context): Schedule? = cached ?: runCatching {
        Schedule(file(c).readFully().toString(Charsets.UTF_8))
    }.getOrNull()?.also { cached = it }

    /** 先解析再落盘：格式不对就抛出，旧课表保留。 */
    @Synchronized fun save(c: Context, json: String) {
        val parsed = Schedule(json)
        val target = file(c)
        val out = target.startWrite()
        try {
            out.write(json.toByteArray())
            target.finishWrite(out)
        } catch (e: Exception) {
            target.failWrite(out)
            throw e
        }
        cached = parsed
    }

    /** 正在收课表时是 0–1，平时为空。界面据此显示接收进度。 */
    @Volatile var receiving: Float? = null
        set(value) { field = value; changed() }

    fun changed() = listeners.forEach { it() }
}
