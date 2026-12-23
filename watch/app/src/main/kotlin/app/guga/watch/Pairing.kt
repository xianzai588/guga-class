package app.guga.watch

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import app.guga.link.WatchLink

/**
 * 哪台手机可以往这块表上传课表。只有手表上点了「同意」、手机又输对数字的那台，同时只认一台；
 * 主界面没开着时不接受新的请求。
 */
object Pairing {
    class Phone(val phone: ByteArray, val secret: ByteArray, val name: String)

    /** [code] 在点「同意」之前为空。 */
    class Request(val owner: Any, val phone: String, val code: String?, val tries: Int = 0) {
        /** 这组数字已经拿来换过密钥。 */
        var used = false
    }

    @Volatile var request: Request? = null
        private set
    /** 主界面正开着。 */
    @Volatile var visible = false
        set(value) {
            if (field == value) return
            field = value
            if (!value) reject()
            onChange()
        }
    /** 刚配好，下一次收课表要显示过程。 */
    @Volatile var fresh = false

    @Volatile var onChange: () -> Unit = {}
    @Volatile var onReject: () -> Unit = {}

    private const val LIFE = 90_000L
    private const val TRIES = 5
    private val main = Handler(Looper.getMainLooper())
    private val expire = Runnable { reject() }

    private fun set(value: Request?) {
        request = value
        main.removeCallbacks(expire)
        if (value != null) main.postDelayed(expire, LIFE)
        Store.changed()
    }

    fun ask(owner: Any, phone: String) = set(Request(owner, phone, null))
    fun accept() { request?.let { set(Request(it.owner, it.phone, WatchLink.code())) } }
    fun reject() { if (request != null) onReject() }
    /** 数字用掉了，换一组；错太多次就挂断，要重新请求、重新同意。 */
    fun again() {
        val now = request ?: return
        if (now.code == null) return
        if (now.tries + 1 >= TRIES) reject() else set(Request(now.owner, now.phone, WatchLink.code(), now.tries + 1))
    }
    fun end() { if (request != null) set(null) }

    private fun prefs(c: Context) = c.getSharedPreferences("pairing", Context.MODE_PRIVATE)
    private fun String.bytes() = Base64.decode(this, Base64.NO_WRAP)
    private fun ByteArray.text() = Base64.encodeToString(this, Base64.NO_WRAP)

    @Synchronized fun watchId(c: Context): ByteArray = prefs(c).getString("watch", null)?.bytes()
        ?: WatchLink.random(WatchLink.ID).also { prefs(c).edit().putString("watch", it.text()).commit() }

    fun load(c: Context): Phone? = prefs(c).run {
        Phone(getString("phone", null)?.bytes() ?: return null, getString("secret", null)?.bytes() ?: return null,
            getString("name", null).orEmpty())
    }

    fun save(c: Context, p: Phone) {
        prefs(c).edit().putString("phone", p.phone.text()).putString("secret", p.secret.text()).putString("name", p.name).commit()
        fresh = true
        onChange()
    }

    /** 手表上断开：那台手机之后传来的都不收。课表留着。 */
    fun forget(c: Context) {
        prefs(c).edit().remove("phone").remove("secret").remove("name").commit()
        onChange()
        Store.changed()
    }
}
