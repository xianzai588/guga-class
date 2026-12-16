package app.guga.schedule

import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * AI 页的粘贴图片和「分享到咕嘎」：只读调用方交来的那几张图，不需要相册权限。
 * 统一解码、按方向摆正、按发送规则缩放后重新编码为 JPEG，拍摄地点等 EXIF 随之去掉。
 * 尺寸规则与 Dart 端 sendSize 一致：普通长边 2048，长截图短边 1280，原图长边 4096，单张不超过 4 MB。
 */
class ImageImport(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "guga/images")
    private val main = Handler(Looper.getMainLooper())
    private val tokens = HashMap<String, Uri>()
    private val pending = mutableListOf<String>()

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "takeShared" -> {
                        result.success(pending.toList())
                        pending.clear()
                    }
                    "clipboardHasImage" -> result.success(clipImage() != null)
                    "clipboardImage" -> result.success(clipImage()?.let(::register))
                    "read" -> {
                        val original = call.argument<Boolean>("original") == true
                        val token = call.argument<String>("token")
                        val bytes = call.argument<ByteArray>("bytes")
                        val uri = token?.let { tokens[it] }
                        if (uri == null && bytes == null) {
                            result.error("missing", "图片已失效，请重新选择", null)
                        } else work.execute {
                            val out = try {
                                if (uri != null) encode(uri, null, original) else encode(null, bytes, original)
                            } catch (_: Exception) {
                                null
                            }
                            main.post {
                                if (out == null) result.error("decode", "无法读取图片", null)
                                else result.success(out)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("platform", "无法读取图片", null)
            }
        }
    }

    /** 收下一次分享。返回 true 表示里面有图片。 */
    fun accept(intent: Intent?): Boolean {
        if (intent == null) return false
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) return false
        val type = intent.type ?: return false
        if (!type.startsWith("image/")) return false
        val uris = mutableListOf<Uri>()
        intent.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let(uris::add)
        }
        if (uris.isEmpty()) {
            @Suppress("DEPRECATION")
            when (intent.action) {
                Intent.ACTION_SEND -> (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let(uris::add)
                else -> intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let(uris::addAll)
            }
        }
        val accepted = uris.filter { it.scheme == "content" }.distinct().take(10)
        if (accepted.isEmpty()) return false
        pending.clear()
        accepted.forEach { pending.add(register(it)) }
        return true
    }

    /** 通知 Dart 有新分享；冷启动时 Dart 还没挂上，会在启动后自己来取。 */
    fun notifyShared() = channel.invokeMethod("shared", null)

    private fun register(uri: Uri): String {
        val token = UUID.randomUUID().toString()
        tokens[token] = uri
        while (tokens.size > 64) tokens.remove(tokens.keys.first())
        return token
    }

    private fun clipImage(): Uri? {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = clipboard.primaryClip ?: return null
        val description = clip.description
        val image = (0 until description.mimeTypeCount).any {
            ClipDescription.compareMimeTypes(description.getMimeType(it), "image/*")
        }
        if (!image) return null
        return (0 until clip.itemCount).firstNotNullOfOrNull { clip.getItemAt(it).uri }
    }

    private fun encode(uri: Uri?, bytes: ByteArray?, original: Boolean): Map<String, Any> {
        val source = decode(uri, bytes)
        var (w, h) = target(source.width, source.height, original)
        var quality = if (original) 92 else 85
        var scaled = scale(source, w, h)
        repeat(6) {
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
            if (out.size() <= MAX_BYTES) {
                return mapOf("bytes" to out.toByteArray(), "width" to w, "height" to h)
            }
            if (quality > 72) {
                quality = max(72, quality - 8)
            } else {
                w = max(1, (w * .8).roundToInt())
                h = max(1, (h * .8).roundToInt())
                scaled = scale(source, w, h)
            }
        }
        throw IllegalStateException("too large")
    }

    private fun decode(uri: Uri?, bytes: ByteArray?): Bitmap {
        if (Build.VERSION.SDK_INT >= 28) {
            val src = if (uri != null) ImageDecoder.createSource(context.contentResolver, uri)
            else ImageDecoder.createSource(java.nio.ByteBuffer.wrap(bytes!!))
            // 先按目标尺寸解码，避免几千万像素的图整张进内存。方向由 ImageDecoder 自动摆正。
            return ImageDecoder.decodeBitmap(src) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val size = info.size
                val limit = 8192
                val long = max(size.width, size.height)
                if (long > limit) {
                    val k = limit.toDouble() / long
                    decoder.setTargetSize((size.width * k).roundToInt(), (size.height * k).roundToInt())
                }
            }
        }
        fun open() = if (uri != null) context.contentResolver.openInputStream(uri)!!
        else bytes!!.inputStream()
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open().use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 4096) sample *= 2
        val bitmap = open().use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: throw IllegalStateException("decode")
        val rotation = try {
            open().use {
                when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                    else -> 0f
                }
            }
        } catch (_: Exception) {
            0f
        }
        if (rotation == 0f) return bitmap
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, Matrix().apply { postRotate(rotation) }, true)
    }

    private fun scale(bitmap: Bitmap, w: Int, h: Int): Bitmap {
        val scaled = if (bitmap.width == w && bitmap.height == h) bitmap
        else Bitmap.createScaledBitmap(bitmap, w, h, true)
        // JPEG 没有透明通道：透明截图垫白底，免得变黑。
        if (!scaled.hasAlpha()) return scaled
        val flat = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        android.graphics.Canvas(flat).apply {
            drawColor(android.graphics.Color.WHITE)
            drawBitmap(scaled, 0f, 0f, null)
        }
        return flat
    }

    companion object {
        private const val MAX_BYTES = 4 * 1024 * 1024
        private val work = Executors.newSingleThreadExecutor()

        /** 与 Dart 端 sendSize 相同的规则。 */
        fun target(width: Int, height: Int, original: Boolean): Pair<Int, Int> {
            val long = max(width, height).toDouble()
            val short = min(width, height).toDouble()
            var k = when {
                original -> 4096 / long
                long / short >= 2.2 -> min(1280 / short, 8192 / long)
                else -> 2048 / long
            }
            if (k > 1) k = 1.0
            return Pair(
                max(1, min(width, (width * k).roundToInt())),
                max(1, min(height, (height * k).roundToInt())),
            )
        }
    }
}
