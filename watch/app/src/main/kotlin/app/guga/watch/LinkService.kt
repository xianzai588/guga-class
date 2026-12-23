package app.guga.watch

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelUuid
import android.os.PowerManager
import android.util.Log
import app.guga.link.WatchLink
import java.nio.ByteBuffer

/**
 * 等手机送课表来：低功耗蓝牙广播加一个 GATT 服务，不需要系统配对。平时一秒左右广播一次，由蓝牙芯片自己发，
 * 不占 CPU。只收手表上同意过的那台手机的加密内容，约定见 [WatchLink]。
 */
@SuppressLint("MissingPermission") // 每次开始监听前都查过 allowed()
class LinkService : Service() {
    /** 一台连着的手机。只在 [worker] 线程上读写。 */
    private inner class Peer(val device: BluetoothDevice) {
        val hello = WatchLink.Hello(Pairing.watchId(this@LinkService), WatchLink.random(WatchLink.NONCE), name())
        var frame = WatchLink.Assembler()
        var reply: ByteArray = hello.bytes()
        var phone: ByteArray? = null
        var phoneName = ""
        var agreement: WatchLink.Agreement? = null
        /** 内容不合约定后不再理会，等它断开。 */
        var broken = false
    }

    private val thread = HandlerThread("guga-link")
    private lateinit var worker: Handler
    private val peers = HashMap<String, Peer>()
    private var server: BluetoothGattServer? = null
    private var advertiser: BluetoothLeAdvertiser? = null

    private val radio = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, 0)) {
                BluetoothAdapter.STATE_ON -> worker.post { listen(); Store.changed() }
                BluetoothAdapter.STATE_TURNING_OFF -> worker.post { close(); Store.changed() }
            }
        }
    }

    override fun onBind(intent: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        thread.start()
        worker = Handler(thread.looper)
        registerReceiver(radio, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
        // 界面打开、关闭或换了手机，广播内容都要跟着换。
        Pairing.onChange = { worker.post { advertise() } }
        Pairing.onReject = { worker.post { drop() } }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "同步课表", NotificationManager.IMPORTANCE_MIN))
        startForeground(1, Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_guga_paw).setContentTitle("等待手机同步课表").setLocalOnly(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE))
            .build())
        worker.post { listen() }
        return START_STICKY
    }

    override fun onDestroy() {
        unregisterReceiver(radio)
        Pairing.onChange = {}
        Pairing.onReject = {}
        worker.post { close(); thread.quitSafely() }
        super.onDestroy()
    }

    private fun adapter() = getSystemService(BluetoothManager::class.java)?.adapter
    private fun name() = adapter()?.name ?: Build.MODEL

    private fun close() {
        runCatching { advertiser?.stopAdvertising(advertising) }
        advertiser = null
        runCatching { server?.close() }
        server = null
        peers.clear()
        Pairing.end()
        Store.receiving = null
    }

    private fun listen() {
        if (server != null || !allowed(this) || adapter()?.isEnabled != true) return
        try {
            val gatt = getSystemService(BluetoothManager::class.java).openGattServer(this, callback)
                ?: throw IllegalStateException("系统没有给出 GATT 服务")
            server = gatt
            gatt.addService(BluetoothGattService(WatchLink.SERVICE, BluetoothGattService.SERVICE_TYPE_PRIMARY).apply {
                addCharacteristic(BluetoothGattCharacteristic(WatchLink.PIPE,
                    BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_READ,
                    BluetoothGattCharacteristic.PERMISSION_WRITE or BluetoothGattCharacteristic.PERMISSION_READ))
            })
            // 服务加好后在 onServiceAdded 里开始广播。
        } catch (e: RuntimeException) {
            Log.w(TAG, "蓝牙服务没有建立，稍后再试", e)
            close()
            worker.postDelayed({ listen() }, 30_000)
        }
    }

    private val advertising = object : AdvertiseCallback() {
        override fun onStartFailure(code: Int) {
            Log.w(TAG, "广播没有开始：$code")
            worker.postDelayed({ advertise() }, 30_000)
        }
    }

    private fun advertise() {
        if (server == null) return
        val target = adapter()?.bluetoothLeAdvertiser ?: return
        try {
            runCatching { target.stopAdvertising(advertising) }
            advertiser = target
            val open = Pairing.visible
            target.startAdvertising(
                AdvertiseSettings.Builder().setConnectable(true).setTimeout(0)
                    .setAdvertiseMode(if (open) AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY else AdvertiseSettings.ADVERTISE_MODE_LOW_POWER)
                    .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM).build(),
                AdvertiseData.Builder().addServiceUuid(ParcelUuid(WatchLink.SERVICE)).build(),
                AdvertiseData.Builder().addServiceData(ParcelUuid(WatchLink.SERVICE),
                    WatchLink.beacon(open, Pairing.load(this)?.secret)).build(),
                advertising)
        } catch (e: RuntimeException) {
            Log.w(TAG, "广播没有开始", e)
        }
    }

    private val callback = object : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            worker.post { if (status == BluetoothGatt.GATT_SUCCESS) advertise() else Log.w(TAG, "服务没加上：$status") }
        }

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, state: Int) {
            worker.post {
                if (state != BluetoothProfile.STATE_CONNECTED) leave(device)
            }
        }

        override fun onCharacteristicReadRequest(device: BluetoothDevice, id: Int, offset: Int, c: BluetoothGattCharacteristic) {
            // 上一帧的处理也在这条线程上，轮到这里时回答一定备好了。
            worker.post {
                val reply = peer(device).reply
                if (offset > reply.size) server?.sendResponse(device, id, BluetoothGatt.GATT_INVALID_OFFSET, offset, null)
                else server?.sendResponse(device, id, BluetoothGatt.GATT_SUCCESS, offset, reply.copyOfRange(offset, reply.size))
            }
        }

        override fun onCharacteristicWriteRequest(device: BluetoothDevice, id: Int, c: BluetoothGattCharacteristic,
                                                  prepared: Boolean, respond: Boolean, offset: Int, value: ByteArray) {
            worker.post {
                val ok = !prepared && take(peer(device), value)
                if (respond) server?.sendResponse(device, id,
                    if (ok) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_FAILURE, offset, null)
            }
        }
    }

    /** 系统会把表上所有蓝牙连接都报过来，真正来读写的才算咕嘎手机。 */
    private fun peer(device: BluetoothDevice) = peers.getOrPut(device.address) {
        Peer(device).also { p ->
            // 半路走远又没报断开的，别一直留着。
            worker.postDelayed({ if (peers[device.address] === p) { server?.cancelConnection(device); leave(device) } }, 180_000)
        }
    }

    private fun leave(device: BluetoothDevice) {
        val gone = peers.remove(device.address) ?: return
        if (Pairing.request?.owner === gone) Pairing.end()
        if (Store.receiving != null) Store.receiving = null
        advertise()
    }

    /** 手表上点了拒绝：挂断正在请求的手机。 */
    private fun drop() {
        val peer = Pairing.request?.owner as? Peer ?: return
        Pairing.end()
        server?.cancelConnection(peer.device)
    }

    private fun take(peer: Peer, chunk: ByteArray): Boolean {
        if (peer.broken) return false
        val frame = peer.frame
        val body = try {
            frame.add(chunk) { head -> if (known(head)) WatchLink.LARGE else WatchLink.SMALL }
        } catch (e: java.io.IOException) {
            Log.w(TAG, "收到的内容不合约定：${e.message}")
            peer.broken = true
            Store.receiving = null
            return false
        }
        val head = frame.peek(1 + WatchLink.ID)
        if (head != null && head[0].toInt() == WatchLink.SCHEDULE && known(head)) Store.receiving = frame.got.toFloat() / frame.size
        if (body == null) return true
        peer.frame = WatchLink.Assembler()
        // 息屏时 CPU 随时会睡，处理期间撑住。
        val awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "guga:link")
        awake.acquire(15_000)
        peer.reply = try {
            handle(peer, body[0].toInt(), body.copyOfRange(1, body.size))
        } catch (e: Exception) {
            Log.w(TAG, "这次请求没有处理成", e)
            byteArrayOf(WatchLink.BAD.toByte())
        } finally {
            Store.receiving = null
            if (awake.isHeld) awake.release()
        }
        return true
    }

    /** 开头是操作加手机编号，编号是同意过的那台才算认识。能不能解开密文另说。 */
    private fun known(head: ByteArray?): Boolean {
        val mine = Pairing.load(this) ?: return false
        return head != null && head[0].toInt() >= WatchLink.SCHEDULE &&
            WatchLink.same(head.copyOfRange(1, head.size), mine.phone)
    }

    private fun handle(peer: Peer, op: Int, data: ByteArray): ByteArray {
        fun say(code: Int) = byteArrayOf(code.toByte())
        when (op) {
            WatchLink.PAIR -> {
                val other = Pairing.request
                if (!Pairing.visible || (other != null && other.owner !== peer)) return say(WatchLink.BUSY)
                peer.phone = data.copyOf(WatchLink.ID)
                peer.phoneName = String(data, WatchLink.ID, minOf(data.size - WatchLink.ID, 60)).trimEnd('\uFFFD')
                Pairing.ask(peer, peer.phoneName)
                return say(WatchLink.OK)
            }
            WatchLink.KEY -> {
                val request = Pairing.request
                // 没点同意之前没有数字，什么都不换。
                val code = request?.takeIf { it.owner === peer }?.code ?: return say(WatchLink.BUSY)
                // 一组数字只换一次密钥，不管猜对猜错，否则可以光换不证明、反复试同一组。
                if (request.used) { Pairing.again(); return say(WatchLink.DENIED) }
                request.used = true
                val speke = WatchLink.Speke(code)
                peer.agreement = null
                val agreement = speke.agree(data, data, speke.public, peer.phone!!, peer.hello)
                peer.agreement = agreement
                return speke.public + agreement.watchProof
            }
            WatchLink.PROOF -> {
                val agreement = peer.agreement
                peer.agreement = null
                if (Pairing.request?.owner !== peer) return say(WatchLink.BUSY)
                if (agreement == null || !WatchLink.same(agreement.phoneProof, data)) {
                    Pairing.again()
                    return say(WatchLink.DENIED)
                }
                Pairing.save(this, Pairing.Phone(peer.phone!!, agreement.secret, peer.phoneName))
                Pairing.end()
                return say(WatchLink.OK)
            }
            WatchLink.SCHEDULE, WatchLink.RING -> {
                val mine = Pairing.load(this)
                if (mine == null || data.size < WatchLink.ID || !WatchLink.same(mine.phone, data.copyOf(WatchLink.ID)))
                    return say(WatchLink.DENIED)
                val session = WatchLink.Session(mine.secret, peer.hello.nonce)
                val plain = try {
                    session.open(op, data.copyOfRange(WatchLink.ID, data.size))
                } catch (e: java.security.GeneralSecurityException) {
                    return say(WatchLink.DENIED)
                }
                val done = try {
                    if (op == WatchLink.SCHEDULE) {
                        Store.save(this, String(WatchLink.gunzip(plain)))
                        Alarms.next(this)
                        true
                    } else Alarms.called(this, ByteBuffer.wrap(plain).long)
                } catch (e: Exception) {
                    Log.w(TAG, "收到的内容不能用", e)
                    false
                }
                return session.seal(-op, say(if (done) WatchLink.OK else WatchLink.BAD))
            }
            else -> return say(WatchLink.BAD)
        }
    }

    companion object {
        private const val TAG = "GugaLink"
        private const val CHANNEL = "link"
        val permissions = if (Build.VERSION.SDK_INT >= 31)
            listOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE) else emptyList()
        fun allowed(c: Context) = permissions.all { c.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

        fun start(c: Context) {
            try { c.startForegroundService(Intent(c, LinkService::class.java)) }
            catch (e: IllegalStateException) { Log.w(TAG, "系统暂不允许后台启动", e) }
        }
    }
}
