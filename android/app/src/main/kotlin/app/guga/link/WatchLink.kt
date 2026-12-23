package app.guga.link

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.math.BigInteger
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.UUID
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * 手机和手表之间的约定。手机工程和 watch/ 工程编译的是同一份文件，只用标准库。
 *
 * 走低功耗蓝牙，不需要系统配对，手表绑着别的手机也能用。手表是 GATT 服务端，只有一个特征值 [PIPE]：
 * 手机把一帧（4 字节长度加内容）分段写进去，再读一次拿回答；刚连上直接读，得到 [Hello]。
 *
 * 第一次连接时手表显示四位数字，手机输入后双方用 SPEKE 换出长期密钥（[Speke]），
 * 之后每次连接都用手表新给的随机数派生会话密钥（[Session]），录下来重放没有用。
 */
object WatchLink {
    val SERVICE: UUID = UUID.fromString("6b1f0c5e-7a52-4c1b-9d53-67756761a001")
    val PIPE: UUID = UUID.fromString("6b1f0c5e-7a52-4c1b-9d53-67756761a002")
    const val VERSION = 1

    // 手机发的帧，首字节是操作。
    /** 想配对：手机编号、手机名。手表回 [OK] 并显示数字，或回 [BUSY]。 */
    const val PAIR = 1
    /** 输好数字：SPEKE 公开值。手表回公开值加证明。 */
    const val KEY = 2
    /** 手机的证明。手表回 [OK] 或 [DENIED]（同时换一组数字）。 */
    const val PROOF = 3
    /** 以下两种是手机编号加密文，手表回加密的 [OK] / [BAD]，不认识这台手机时回明文 [DENIED]。 */
    const val SCHEDULE = 10
    const val RING = 11

    const val OK = 1
    const val BAD = 2
    const val BUSY = 3
    const val DENIED = 4

    const val ID = 8
    const val NONCE = 16
    /** 没验明身份前只收这么长，免得被人塞满内存。 */
    const val SMALL = 1024
    const val LARGE = 2 shl 20
    private const val PLAIN = 8 shl 20

    private val random = SecureRandom()
    fun random(size: Int) = ByteArray(size).also(random::nextBytes)
    fun code() = "%04d".format(random.nextInt(10_000))

    fun hmac(key: ByteArray, vararg parts: ByteArray): ByteArray = Mac.getInstance("HmacSHA256").run {
        init(SecretKeySpec(key, "HmacSHA256"))
        parts.forEach(::update)
        doFinal()
    }
    fun same(a: ByteArray, b: ByteArray) = MessageDigest.isEqual(a, b)

    fun frame(body: ByteArray): ByteArray = ByteBuffer.allocate(4 + body.size).putInt(body.size).put(body).array()

    /** 广播里带的 9 字节：是否正等着配对，加一段只有配过对的手机认得出的标记。标记每次广播都换，别人没法靠它跟踪。 */
    fun beacon(open: Boolean, secret: ByteArray?): ByteArray {
        val salt = random(4)
        val mark = if (secret == null) random(4) else hmac(secret, salt).copyOf(4)
        return byteArrayOf(if (open) 1 else 0) + salt + mark
    }
    fun isOpen(beacon: ByteArray?) = beacon != null && beacon.size == 9 && beacon[0].toInt() == 1
    fun isMine(beacon: ByteArray?, secret: ByteArray) = beacon != null && beacon.size == 9 &&
        same(hmac(secret, beacon.copyOfRange(1, 5)).copyOf(4), beacon.copyOfRange(5, 9))

    fun gzip(plain: ByteArray): ByteArray =
        ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(plain) } }.toByteArray()

    fun gunzip(packed: ByteArray): ByteArray {
        val out = ByteArrayOutputStream()
        GZIPInputStream(ByteArrayInputStream(packed)).use { zip ->
            val buffer = ByteArray(16 * 1024)
            while (true) {
                val n = zip.read(buffer)
                if (n < 0) break
                out.write(buffer, 0, n)
                if (out.size() > PLAIN) throw IOException("课表太大")
            }
        }
        return out.toByteArray()
    }

    /** 连上后读到的第一份内容。 */
    class Hello(val watch: ByteArray, val nonce: ByteArray, val name: String) {
        fun bytes() = byteArrayOf(VERSION.toByte()) + watch + nonce + name.toByteArray().copyOf(minOf(name.toByteArray().size, 60))

        companion object {
            fun parse(b: ByteArray): Hello {
                if (b.size < 1 + ID + NONCE) throw IOException("不是咕嘎手表")
                if (b[0].toInt() != VERSION) throw IOException("两边的咕嘎版本对不上，请都更新到最新版")
                return Hello(b.copyOfRange(1, 1 + ID), b.copyOfRange(1 + ID, 1 + ID + NONCE),
                    String(b, 1 + ID + NONCE, b.size - 1 - ID - NONCE).trimEnd('\uFFFD'))
            }
        }
    }

    /** 把分段写进来的字节拼回一帧。 */
    class Assembler {
        private var head = ByteArray(0)
        private var body: ByteArray? = null
        var got = 0
            private set
        val size get() = body?.size ?: 0

        /** 已收到的内容开头 [n] 字节，还不够就为空。 */
        fun peek(n: Int): ByteArray? = body?.takeIf { got >= n }?.copyOf(n)

        /** 收齐时返回整帧内容；[limit] 按已收到的开头决定允许多长。 */
        fun add(chunk: ByteArray, limit: (ByteArray?) -> Int): ByteArray? {
            var at = 0
            if (body == null) {
                val need = minOf(4 - head.size, chunk.size)
                head += chunk.copyOf(need)
                at = need
                if (head.size < 4) return null
                val size = ByteBuffer.wrap(head).int
                if (size !in 1..LARGE) throw IOException("长度不对")
                body = ByteArray(size)
            }
            val target = body!!
            val n = chunk.size - at
            if (got + n > target.size) throw IOException("多出了内容")
            chunk.copyInto(target, got, at)
            got += n
            if (target.size > SMALL && target.size > limit(peek(1 + ID))) throw IOException("太长")
            return if (got == target.size) target else null
        }
    }

    /** 一次连接里的加密收发。 */
    class Session(secret: ByteArray, nonce: ByteArray) {
        private val key = SecretKeySpec(hmac(secret, nonce, "session".toByteArray()), "AES")

        private fun cipher(mode: Int, iv: ByteArray, label: Int) = Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(mode, key, GCMParameterSpec(128, iv))
            updateAAD(byteArrayOf(label.toByte()))
        }
        /** [label] 是操作编号，手表的回答用负数，避免把一种内容当成另一种。 */
        fun seal(label: Int, plain: ByteArray): ByteArray {
            val iv = random(12)
            return iv + cipher(Cipher.ENCRYPT_MODE, iv, label).doFinal(plain)
        }
        fun open(label: Int, sealed: ByteArray): ByteArray {
            if (sealed.size < 28) throw IOException("内容不完整")
            return cipher(Cipher.DECRYPT_MODE, sealed.copyOf(12), label).doFinal(sealed, 12, sealed.size - 12)
        }
    }

    /**
     * SPEKE（ISO/IEC 11770-4）：用四位数字换出强密钥。数字只决定底数，通信内容里推不出它，
     * 猜错一次就要和手表重来一次，而手表每试一次就换一组数字。
     */
    class Speke(code: String) {
        private val secret = BigInteger(256, random).setBit(255)
        private val base: BigInteger
        val public: ByteArray

        init {
            val wide = ByteArrayOutputStream()
            for (i in 0 until 8) wide.write(MessageDigest.getInstance("SHA-256").digest("guga-watch-$i-$code".toByteArray()))
            base = BigInteger(1, wide.toByteArray()).mod(P).modPow(BigInteger.valueOf(2), P)
            public = fixed(base.modPow(secret, P))
        }

        /** 双方的公开值、编号和本次连接的随机数都进密钥，换一处就对不上。 */
        fun agree(peer: ByteArray, phoneKey: ByteArray, watchKey: ByteArray, phone: ByteArray, hello: Hello): Agreement {
            val other = BigInteger(1, peer)
            if (peer.size != SIZE || other <= BigInteger.ONE || other >= P - BigInteger.ONE) throw IOException("公开值不对")
            val shared = fixed(other.modPow(secret, P))
            return Agreement(hmac(hello.nonce, "guga-watch".toByteArray(), phone, hello.watch, phoneKey, watchKey, shared))
        }

        companion object {
            const val SIZE = 256
            private fun fixed(n: BigInteger): ByteArray {
                val raw = n.toByteArray().let { if (it.size > SIZE) it.copyOfRange(it.size - SIZE, it.size) else it }
                return ByteArray(SIZE - raw.size) + raw
            }
            /** RFC 3526 第 14 组，2048 位安全素数。 */
            val P = BigInteger(
                "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD" +
                "EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED" +
                "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F" +
                "83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B" +
                "E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA0510" +
                "15728E5A8AACAA68FFFFFFFFFFFFFFFF", 16)
        }
    }

    class Agreement(private val key: ByteArray) {
        val phoneProof get() = hmac(key, "phone".toByteArray())
        val watchProof get() = hmac(key, "watch".toByteArray())
        /** 双方存下来的长期密钥。 */
        val secret get() = hmac(key, "secret".toByteArray())
    }
}
