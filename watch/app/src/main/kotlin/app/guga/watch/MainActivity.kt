package app.guga.watch

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import java.time.LocalDate
import java.time.LocalDateTime

class MainActivity : Activity() {
    private lateinit var view: WatchView
    private var fixed: LocalDateTime? = null
    private var empty = false
    private val changed = { runOnUiThread { refresh() } }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        view = WatchView(this, { fixed ?: LocalDateTime.now(ZONE) }, ::fix, ::finish) { Pairing.forget(this) }
        view.isFocusable = true
        view.isFocusableInTouchMode = true
        setContentView(view)
        // 调试包可指定时刻和页面，或装作还没有课表，用来对照设计稿截图；正式包忽略。
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            fixed = intent.getStringExtra("now")?.let(LocalDateTime::parse)
            empty = intent.getBooleanExtra("empty", false)
            intent.getStringExtra("feed")?.let { Updates.feeds = listOf(it) }
            view.round = intent.getBooleanExtra("round", false)
            view.show(intent.getIntExtra("page", 0), intent.getStringExtra("day")?.let(LocalDate::parse))
        }
        connect()
    }

    override fun onResume() {
        super.onResume()
        Store.listeners += changed
        refresh()
        view.requestFocus()
        view.run(true)
        Pairing.visible = true
    }

    override fun onPause() {
        view.run(false)
        Pairing.visible = false
        Updates.leave()
        Store.listeners -= changed
        super.onPause()
    }

    private fun refresh() {
        val adapter = getSystemService(BluetoothManager::class.java)?.adapter
        view.ready = when {
            adapter == null -> WatchView.Ready.NONE
            !LinkService.allowed(this) -> WatchView.Ready.DENIED
            !adapter.isEnabled -> WatchView.Ready.OFF
            else -> WatchView.Ready.YES
        }
        view.request = Pairing.request
        view.paired = Pairing.load(this)?.name
        view.update = Updates.state
        view.link(Store.receiving, if (empty) null else Store.load(this), Pairing.fresh)
        view.describe()
    }

    /** 等待页上的按钮：开蓝牙，或补权限。 */
    private fun fix() {
        if (view.ready != WatchView.Ready.OFF) return connect()
        // 有的表没有系统的「是否打开蓝牙」弹窗，退回蓝牙设置页。
        for (action in listOf(BluetoothAdapter.ACTION_REQUEST_ENABLE, Settings.ACTION_BLUETOOTH_SETTINGS)) try {
            startActivity(Intent(action))
            return
        } catch (e: RuntimeException) {
            Log.w("GugaWatch", "打不开 $action", e)
        }
    }

    /** 要权限并开始等手机。 */
    private fun connect() {
        val need = buildList {
            addAll(LinkService.permissions)
            if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS)
        }.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (need.isNotEmpty()) requestPermissions(need.toTypedArray(), 1)
        LinkService.start(this)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        LinkService.start(this)
        refresh()
    }

    @Deprecated("手表系统的返回键仍走这里")
    override fun onBackPressed() {
        if (!view.back()) @Suppress("DEPRECATION") super.onBackPressed()
    }
}
