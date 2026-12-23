package app.guga.watch

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.os.Build
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * 检查更新：手表自己联网，先问 Gitee，问不到再问 GitHub。每个正式版都附带一份 guga-watch.json，
 * 写着手表版的版本、更新内容和校验值（由 tool/watch_release.py 生成），手机版的版本号和说明不看。
 */
object Updates {
    class Info(val version: String, val code: Int, val notes: List<String>, val url: String, val size: Long, val sha256: String)

    sealed class State {
        object Idle : State()
        object Checking : State()
        object Latest : State()
        class Fresh(val info: Info) : State()
        class Loading(val info: Info, val part: Float) : State()
        /** 已交给系统的安装界面，等用户点。 */
        class Asking(val info: Info) : State()
        /** [info] 不为空时是下载或安装没成，重试接着装；为空时是没查成。 */
        class Failed(val title: String, val detail: String, val info: Info?) : State()
    }

    @Volatile var state: State = State.Idle
        private set(value) { field = value; Store.changed() }

    private const val MANIFEST = "guga-watch.json"
    private const val TAG = "GugaUpdate"
    /** 调试包可以换成电脑上的假更新源。 */
    var feeds = listOf(
        "https://gitee.com/api/v5/repos/chunhezi/guga-class/releases?page=1&per_page=30&direction=desc",
        "https://api.github.com/repos/zhouwu97/guga-class/releases?per_page=30")

    private val worker = Executors.newSingleThreadExecutor()

    /** 用户合上了更新过程。 */
    fun reset() {
        val info = when (val s = state) { is State.Asking -> s.info; is State.Failed -> s.info; else -> null }
        state = if (info == null) State.Idle else State.Fresh(info)
    }

    /** 离开「关于」页：查过的结果会过时，下次重新查。 */
    fun leave() { if (state.let { it is State.Latest || it is State.Failed }) state = State.Idle }

    fun check(context: Context) {
        if (state is State.Checking || state is State.Loading) return
        val c = context.applicationContext
        state = State.Checking
        worker.execute {
            state = try {
                val info = latest()
                if (info != null && info.code > BuildInfo.code(c)) State.Fresh(info) else State.Latest
            } catch (e: Exception) {
                Log.w(TAG, "没查成", e)
                // 先连了再说：借手机蓝牙上网的表，系统不一定报告有网络。
                if (c.getSystemService(ConnectivityManager::class.java).activeNetwork == null)
                    State.Failed("手表没联网", "连上 Wi-Fi 再试", null)
                else State.Failed("没查成", "网络不稳，过会儿再试", null)
            }
        }
    }

    /** 两个源都没有附带手表版时为空；都连不上时抛出。 */
    private fun latest(): Info? {
        var failure: Exception? = null
        var answered = false
        for (feed in feeds) try {
            val found = pick(text(feed, 4L shl 20))
            answered = true
            if (found != null) return parse(text(found.getValue(MANIFEST), 64L shl 10), found)
        } catch (e: Exception) {
            Log.w(TAG, "这个源没查成：$feed", e)
            failure = e
        }
        if (!answered) throw failure ?: IOException("没有更新源")
        return null
    }

    /** 版本最高的、附带 [MANIFEST] 的正式版里，各个附件的下载地址。 */
    fun pick(releases: String): Map<String, String>? {
        val list = JSONArray(releases)
        return (0 until list.length()).map(list::getJSONObject)
            .filter { !it.optBoolean("draft") && !it.optBoolean("prerelease") }
            .mapNotNull { r ->
                val version = Regex("^[vV]?(\\d+)\\.(\\d+)\\.(\\d+)$").find(r.optString("tag_name")) ?: return@mapNotNull null
                val assets = r.optJSONArray("assets") ?: return@mapNotNull null
                val urls = (0 until assets.length()).map(assets::getJSONObject)
                    .associate { it.optString("name") to it.optString("browser_download_url") }
                if (MANIFEST !in urls) null else version.groupValues.drop(1).map(String::toInt) to urls
            }
            .maxWithOrNull(compareBy({ it.first[0] }, { it.first[1] }, { it.first[2] }))?.second
    }

    fun parse(manifest: String, assets: Map<String, String>): Info = JSONObject(manifest).run {
        val notes = optJSONArray("notes")
        Info(getString("version"), getInt("code"), (0 until (notes?.length() ?: 0)).map(notes!!::getString),
            assets[getString("apk")] ?: throw IOException("发布里没有手表安装包"), getLong("size"), getString("sha256").lowercase())
    }

    private fun text(url: String, limit: Long) = java.io.ByteArrayOutputStream().also { fetch(url, limit, it) {} }.toString("UTF-8")

    private fun fetch(url: String, limit: Long, out: OutputStream, progress: (Long) -> Unit) {
        val link = URL(url).openConnection() as HttpURLConnection
        try {
            link.connectTimeout = 10_000
            link.readTimeout = 15_000
            link.setRequestProperty("User-Agent", "guga-watch")
            if (link.responseCode != 200) throw IOException("HTTP ${link.responseCode}")
            link.inputStream.use { input ->
                val buffer = ByteArray(16 shl 10)
                var got = 0L
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    got += n
                    if (got > limit) throw IOException("内容太大")
                    out.write(buffer, 0, n)
                    progress(got)
                }
            }
        } finally {
            link.disconnect()
        }
    }

    /** 下载、核对，再交给系统安装；系统会再核对签名，并让用户点确认。 */
    fun install(context: Context, info: Info) {
        if (state is State.Loading) return
        val c = context.applicationContext
        state = State.Loading(info, 0f)
        worker.execute {
            val apk = File(c.cacheDir, "update.apk")
            try {
                val digest = MessageDigest.getInstance("SHA-256")
                var shown = 0
                apk.outputStream().use { file ->
                    val out = object : OutputStream() {
                        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)
                        override fun write(b: ByteArray, off: Int, len: Int) { file.write(b, off, len); digest.update(b, off, len) }
                    }
                    fetch(info.url, info.size, out) { got ->
                        val percent = (got * 100 / info.size).toInt()
                        if (percent != shown) { shown = percent; state = State.Loading(info, percent / 100f) }
                    }
                }
                if (digest.digest().joinToString("") { "%02x".format(it) } != info.sha256) throw IOException("安装包不完整")
                state = State.Asking(info)
                commit(c, apk)
            } catch (e: IOException) {
                Log.w(TAG, "没下载成", e)
                state = State.Failed("没下载成", "网络不稳，过会儿再试", info)
            } catch (e: RuntimeException) {
                Log.w(TAG, "交不给系统安装", e)
                state = State.Failed("装不上", "这块表不让自己更新", info)
            } finally {
                apk.delete()
            }
        }
    }

    private fun commit(c: Context, apk: File) {
        val installer = c.packageManager.packageInstaller
        val id = installer.createSession(PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            .apply { setAppPackageName(c.packageName) })
        installer.openSession(id).use { session ->
            session.openWrite("guga", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            // 系统要往这个意图里填结果，必须可变。
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            session.commit(PendingIntent.getBroadcast(c, 0, Intent(c, InstallReceiver::class.java), flags).intentSender)
        }
    }

    /** 系统安装的进展。装成时本进程会被换掉，走不到这里。 */
    fun answered(c: Context, status: Int, confirm: Intent?, message: String?) {
        val info = (state as? State.Asking)?.info
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> try {
                // 上次没点完的安装界面还留在后台时，OPPO 会把它翻出来，变成点不动的空白页，先清掉。
                c.startActivity(confirm!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
            } catch (e: RuntimeException) {
                Log.w(TAG, "打不开系统安装界面", e)
                state = State.Failed("装不上", "这块表不让自己更新", info)
            }
            PackageInstaller.STATUS_SUCCESS -> state = State.Idle
            // 用户在系统界面点了取消。
            PackageInstaller.STATUS_FAILURE_ABORTED -> state = if (info == null) State.Idle else State.Fresh(info)
            else -> {
                Log.w(TAG, "系统没装成：$status $message")
                state = State.Failed("没装成", "过会儿再试", info)
            }
        }
    }
}

class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) = Updates.answered(c,
        intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE),
        @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_INTENT),
        intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE))
}

/** 现在装着的这一版。 */
object BuildInfo {
    fun version(c: Context): String = c.packageManager.getPackageInfo(c.packageName, 0).versionName.orEmpty()
    @Suppress("DEPRECATION")
    fun code(c: Context): Int = c.packageManager.getPackageInfo(c.packageName, 0).versionCode
    /** 这版更新了什么，每行一条；发布时写进 guga-watch.json 的也是这一份。 */
    fun notes(c: Context): List<String> =
        c.resources.openRawResource(R.raw.whatsnew).bufferedReader().use { it.readLines() }.filter(String::isNotBlank)
}
