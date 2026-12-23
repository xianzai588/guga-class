package app.guga.schedule

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.ParcelUuid
import android.os.SystemClock
import app.guga.link.WatchLink
import java.io.IOException
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/** 和一块手表的一次低功耗蓝牙连接，把系统回调收成同步调用；只能在后台线程用。 */
@SuppressLint("MissingPermission")
class WatchGatt private constructor(private val c: Context, private val device: BluetoothDevice) : AutoCloseable {
    private class Event(val kind: Int, val status: Int, val value: ByteArray? = null)

    private val events = LinkedBlockingQueue<Event>()
    private var gatt: BluetoothGatt? = null
    private lateinit var pipe: BluetoothGattCharacteristic
    private var chunk = 20
    @Volatile private var closed = false
    lateinit var hello: WatchLink.Hello
        private set

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, state: Int) {
            events.put(Event(if (state == BluetoothProfile.STATE_CONNECTED) LINKED else LOST, status))
        }
        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) chunk = minOf(mtu - 3, 509)
            events.put(Event(MTU, 0))
        }
        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) { events.put(Event(SERVICES, status)) }
        override fun onCharacteristicWrite(g: BluetoothGatt, x: BluetoothGattCharacteristic, status: Int) { events.put(Event(WRITTEN, status)) }
        @Deprecated("Android 12 仍走这个回调；13 起默认实现也会转到这里")
        override fun onCharacteristicRead(g: BluetoothGatt, x: BluetoothGattCharacteristic, status: Int) {
            @Suppress("DEPRECATION")
            events.put(Event(READ, status, x.value?.clone()))
        }
    }

    private fun await(kind: Int, until: Long): Event {
        while (true) {
            val left = until - SystemClock.elapsedRealtime()
            val e = (if (left > 0) events.poll(left, TimeUnit.MILLISECONDS) else null) ?: throw IOException("手表没有回应")
            if (closed || e.kind == LOST) throw IOException("和手表的连接断了")
            if (e.kind != kind) continue
            if (e.status != BluetoothGatt.GATT_SUCCESS) throw IOException("蓝牙出错（${e.status}）")
            return e
        }
    }

    private fun open(until: Long) {
        val g = device.connectGatt(c, false, callback, BluetoothDevice.TRANSPORT_LE) ?: throw IOException("蓝牙没有准备好")
        gatt = g
        await(LINKED, until)
        g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH)
        if (g.requestMtu(512)) await(MTU, until)
        if (!g.discoverServices()) throw IOException("蓝牙没有准备好")
        await(SERVICES, until)
        pipe = g.getService(WatchLink.SERVICE)?.getCharacteristic(WatchLink.PIPE) ?: throw IOException("这不是咕嘎手表")
        hello = WatchLink.Hello.parse(read(until))
    }

    @Suppress("DEPRECATION")
    private fun read(until: Long): ByteArray {
        if (!gatt!!.readCharacteristic(pipe)) throw IOException("蓝牙没有准备好")
        return await(READ, until).value ?: ByteArray(0)
    }

    /** 送一帧，读回答。 */
    @Suppress("DEPRECATION")
    fun ask(body: ByteArray, timeout: Long = 10_000): ByteArray {
        val until = SystemClock.elapsedRealtime() + timeout
        val frame = WatchLink.frame(body)
        var at = 0
        while (at < frame.size) {
            val end = minOf(at + chunk, frame.size)
            pipe.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            pipe.value = frame.copyOfRange(at, end)
            if (!gatt!!.writeCharacteristic(pipe)) throw IOException("蓝牙没有准备好")
            await(WRITTEN, until)
            at = end
        }
        return read(until)
    }

    /** 可以在别的线程调用，会让正在等的 [ask] 立刻报断开。 */
    override fun close() {
        closed = true
        events.put(Event(LOST, 0))
        gatt?.run { disconnect(); close() }
        gatt = null
    }

    companion object {
        private const val LINKED = 1
        private const val LOST = 2
        private const val MTU = 3
        private const val SERVICES = 4
        private const val WRITTEN = 5
        private const val READ = 6

        /** 连接建立偶尔会莫名失败，再试一次。 */
        fun connect(c: Context, device: BluetoothDevice, timeout: Long): WatchGatt {
            val until = SystemClock.elapsedRealtime() + timeout
            var last: IOException? = null
            repeat(2) {
                val link = WatchGatt(c, device)
                try {
                    link.open(until)
                    return link
                } catch (e: IOException) {
                    link.close()
                    last = e
                    if (SystemClock.elapsedRealtime() + 1_000 > until) throw e
                }
            }
            throw last!!
        }

        /** 搜 [timeout] 毫秒内满足 [accept] 的手表；[settle] 是搜到第一块后再等多久，挑信号最强（离得最近）的。 */
        fun find(c: Context, timeout: Long, settle: Long, accept: (ByteArray?) -> Boolean): BluetoothDevice? {
            val scanner = c.getSystemService(BluetoothManager::class.java)?.adapter?.bluetoothLeScanner
                ?: throw IOException("手机蓝牙没有打开")
            val found = LinkedBlockingQueue<ScanResult>()
            var failed = 0
            val callback = object : ScanCallback() {
                override fun onScanResult(type: Int, r: ScanResult) {
                    if (accept(r.scanRecord?.getServiceData(ParcelUuid(WatchLink.SERVICE)))) found.put(r)
                }
                override fun onScanFailed(code: Int) { failed = code }
            }
            scanner.startScan(listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(WatchLink.SERVICE)).build()),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), callback)
            try {
                var best = found.poll(timeout, TimeUnit.MILLISECONDS)
                if (best == null && failed != 0) throw IOException("搜索太频繁，请过半分钟再试")
                val until = SystemClock.elapsedRealtime() + settle
                while (best != null) {
                    val next = found.poll((until - SystemClock.elapsedRealtime()).coerceAtLeast(0), TimeUnit.MILLISECONDS) ?: break
                    if (next.rssi > best.rssi) best = next
                }
                return best?.device
            } finally {
                runCatching { scanner.stopScan(callback) }
            }
        }
    }
}
