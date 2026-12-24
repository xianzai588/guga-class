package app.guga.watch

import android.graphics.Canvas
import android.graphics.Paint
import kotlin.math.PI
import kotlin.math.sin

enum class Mood { SLEEP, LISTEN, WORK, HAPPY, WAIT }

/**
 * 像素小咕嘎，和手机端 lib/features/ai/mascot.dart 是同一套像素与动作；
 * PetTest 会拿两边对照，改一边忘了另一边测试会失败。
 */
object Pet {
    /** 换帧间隔，和手机端相同，一秒不到 4 帧。 */
    const val TICK = 280L
    const val HOP = 440L

    val palette = mapOf(
        'K' to 0xff4a3b45, 'H' to 0xfff3dedf, 'h' to 0xffd6b2bb, 'E' to 0xfff29bb2, 'W' to 0xffffffff,
        'B' to 0xff2a2229, 'S' to 0xffffeee6, 'P' to 0xffc24d86, 'w' to 0xffffffff, 'p' to 0xfff8a9b9,
        'M' to 0xffc0506a, 'D' to 0xff2d2830, 'G' to 0xfff2c14e, 'Y' to 0xffffcc33, 'O' to 0xffe08a00,
        'C' to 0xff34c759, 'U' to 0xff5b8def, 'u' to 0xffcfe0ff, 'k' to 0xff8a8a8e, 'R' to 0xffff5c8a,
    ).mapValues { it.value.toInt() }

    /** 左半边，右半边镜像。 */
    val half = listOf(
        "....KK.....", "...KEEK.KKK", "...KEEKKWWW", "..KHEHBBKWK", "..KHHHBBHHH", ".KHHHHHHHHH",
        ".KHHhHHHHHH", "KHHhHHHhHHH", "KHhHHSSHSSS", "KHhHSSSSSSS", "KHhSKKKSSSS", "KHhSPwPSSSS",
        "KHhSPPPSSSS", "KHhSppSSSSM", ".KHhSSSSSSS", ".KHHhKKSSSS", "..KHHKWWWWG", "..KHhKDDWWW",
        "..KHhKDDWWW", "...KHKDDWWW", "....KKDDDWW", ".....KKKKKK",
    )
    val happy = mapOf(10 to "KHhSSKSSSSS", 11 to "KHhSKSKSSSS", 12 to "KHhSSSSSSSS", 13 to "KHhSppSSSMM")
    val blink = mapOf(10 to "KHhSSSSSSSS", 11 to "KHhSKKKSSSS", 12 to "KHhSSSSSSSS", 13 to "KHhSppSSSSM")
    val sleep = mapOf(10 to "KHhSSSSSSSS", 11 to "KHhSKKKSSSS", 12 to "KHhSSSSSSSS", 13 to "KHhSppSSSSS")
    val work = mapOf(10 to "KHhSSSSSSSS", 11 to "KHhSKKKSSSS", 12 to "KHhSPPPSSSS")

    private const val OX = 3
    private const val OY = 3
    private val paw = listOf(
        "20,11K", "21,11K", "19,12K", "20,12H", "21,12H", "22,12K", "19,13K", "20,13H", "21,13H", "22,13K",
        "20,14K", "21,14K", "19,15K", "20,15D", "19,16D",
    ).map { Triple(it.substringBefore(',').toInt(), it.substringAfter(',').dropLast(1).toInt(), it.last()) }
    private val star = listOf(1 to 2, 0 to 3, 1 to 3, 2 to 3, 1 to 4)
    private val heart = listOf(0 to 0, 2 to 0, 0 to 1, 1 to 1, 2 to 1, 1 to 2)
    private val bookInk = listOf(
        Triple(7, 18, 'U'), Triple(8, 18, 'U'), Triple(11, 19, 'u'), Triple(12, 19, 'u'),
        Triple(7, 20, 'u'), Triple(14, 18, 'U'), Triple(14, 20, 'u'))

    private val paint by lazy { Paint().apply { isAntiAlias = false } }

    /** 坐在 [ledge] 这条线上，左边从 [x] 起，每个像素块 [u] 宽；整个角色占 28×25 块。[hop] 是蹦跳进度 0–1。 */
    fun draw(c: Canvas, mood: Mood, x: Float, ledge: Float, u: Float, frame: Int, hop: Float = 0f) {
        val phase = frame % 4
        val up = if (hop > 0f && hop < 1f) sin(hop * PI).toFloat() * 3.2f else 0f
        val top = ledge - (OY + half.size) * u
        fun px(a: Number, b: Number, k: Char) {
            paint.color = palette.getValue(k)
            val l = x + a.toFloat() * u
            val t = top + b.toFloat() * u
            // 多画一丝，避免缩放后块与块之间露缝。
            c.drawRect(l, t, l + u + .4f, t + u + .4f, paint)
        }
        val dy = OY - up + if (mood == Mood.WORK && phase % 2 == 1) -.5f else 0f
        val face = when (mood) {
            Mood.SLEEP -> sleep
            Mood.WORK -> work
            Mood.HAPPY -> happy
            else -> if (frame % 16 == 14) blink else emptyMap()
        }
        for (y in half.indices) {
            val left = face[y] ?: half[y]
            val row = left + left.reversed()
            for (i in row.indices) if (row[i] != '.') px(i + OX, y + dy, row[i])
        }
        when (mood) {
            Mood.SLEEP -> {
                val z = if (phase < 2) listOf(23 to 5, 24 to 5, 24 to 6, 23 to 7, 24 to 7)
                    else listOf(25 to 1, 26 to 1, 27 to 1, 26 to 2, 25 to 3, 26 to 3, 27 to 3)
                for ((a, b) in z) px(a, b, 'k')
            }
            Mood.LISTEN -> if (phase < 2) for ((a, b) in star) px(a + 24, b, 'Y')
            Mood.WORK -> {
                for (a in 6..15) for (b in 17..20) px(a + OX, b + dy, 'w')
                for (a in 6..15) for (b in listOf(16, 21)) px(a + OX, b + dy, 'K')
                for (b in 17..20) for (a in listOf(5, 16)) px(a + OX, b + dy, 'K')
                for ((a, b, k) in bookInk) px(a + OX, b + dy, k)
            }
            Mood.HAPPY -> {
                val drift = if (phase % 2 == 1) -1 else 0
                for ((a, b) in heart) px(24 + a, 3 + b + drift - up * .5f, 'R')
                if (phase % 2 == 0) for ((a, b) in star) px(a, b, 'Y')
            }
            Mood.WAIT -> {
                val wave = phase % 2
                for ((a, b, k) in paw) px(a + OX + wave, b + dy - wave, k)
                if (phase != 3) for (a in 25..26) for (b in listOf(0, 1, 2, 4)) px(a, b, 'O')
            }
        }
    }
}
