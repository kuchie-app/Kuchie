package app.kuchie.reader

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import androidx.core.graphics.scale
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/** Image work Android does better than Dart: strips of tall pages, small covers, odd formats. */
class ImageBridge(private val activity: Activity) {

    // Strips of one page come from one decoder, which is not safe to share between threads.
    private val stripWorker = Executors.newSingleThreadExecutor { Thread(it, "kuchie-strips") }
    private val pages = HashMap<String, OpenPage>()

    private class OpenPage(val decoder: BitmapRegionDecoder) {
        val owners = HashSet<String>()
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/image_transcoder").setMethodCallHandler { call, result ->
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                "transcodeFileToJpeg" -> result.answer("transcode_failed") {
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && toJpeg(call.file())
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "kuchie/cover_thumbnail").setMethodCallHandler { call, result ->
            when (call.method) {
                "shrink" -> result.answer("shrink_failed") {
                    shrink(call.file(), call.argument<Int>("maxPixels") ?: 600)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "kuchie/clipboard").setMethodCallHandler { call, result ->
            when (call.method) {
                "copyImage" -> result.answer("copy_failed") {
                    val address = FileProvider.getUriForFile(
                        activity,
                        "${activity.packageName}.fileprovider",
                        call.file(),
                    )
                    val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    clipboard.setPrimaryClip(ClipData.newUri(activity.contentResolver, "image", address))
                    true
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, "kuchie/page_strips").setMethodCallHandler { call, result ->
            when (call.method) {
                "decodeStrip" -> strips(result) { strip(call) }
                "release" -> strips(result) { release(call) }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        stripWorker.execute {
            pages.values.forEach { it.decoder.recycle() }
            pages.clear()
        }
        stripWorker.shutdown()
    }

    private fun MethodCall.file() = File(requireNotNull(argument<String>("path")) { "path is required" })

    private fun strips(result: MethodChannel.Result, work: () -> Any?) = stripWorker.execute {
        val outcome = runCatching(work)
        onMain { outcome.fold(result::success) { result.error("strip_failed", it.message, null) } }
    }

    private fun strip(call: MethodCall): Map<String, Any> {
        val path = requireNotNull(call.argument<String>("path"))
        val top = requireNotNull(call.argument<Int>("top"))
        val height = requireNotNull(call.argument<Int>("height"))
        val page = pages.getOrPut(path) {
            @Suppress("DEPRECATION")
            OpenPage(requireNotNull(BitmapRegionDecoder.newInstance(path, false)))
        }
        page.owners += requireNotNull(call.argument<String>("owner"))
        try {
            require(top >= 0 && height in 1..4096 && top.toLong() + height <= page.decoder.height)
            val options = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
            val area = Rect(0, top, page.decoder.width, top + height)
            val bitmap = requireNotNull(page.decoder.decodeRegion(area, options))
            try {
                // ARGB_8888 already lies in memory as RGBA bytes.
                val pixels = ByteBuffer.allocate(bitmap.byteCount)
                bitmap.copyPixelsToBuffer(pixels)
                return mapOf("rgba" to pixels.array(), "width" to bitmap.width, "height" to bitmap.height)
            } finally {
                bitmap.recycle()
            }
        } catch (error: Throwable) {
            pages.remove(path)?.decoder?.recycle()
            throw error
        }
    }

    private fun release(call: MethodCall): Any? {
        val path = call.argument<String>("path")
        val page = pages[path] ?: return null
        page.owners -= call.argument<String>("owner").orEmpty()
        if (page.owners.isEmpty()) {
            page.decoder.recycle()
            pages.remove(path)
        }
        return null
    }

    /** Rewrites a cover with its longer side at most [maxPixels]; false when that saves nothing. */
    private fun shrink(file: File, maxPixels: Int): Boolean {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        val longest = max(bounds.outWidth, bounds.outHeight)
        if (longest <= maxPixels) return false
        val options = BitmapFactory.Options().apply {
            // Decoded at the next power of two above the target, so a poster never fills memory.
            inSampleSize = Integer.highestOneBit(longest / maxPixels)
        }
        val decoded = BitmapFactory.decodeFile(file.path, options) ?: return false
        val scale = maxPixels.toFloat() / max(decoded.width, decoded.height)
        val small = if (scale < 1) {
            decoded.scale((decoded.width * scale).roundToInt(), (decoded.height * scale).roundToInt())
        } else {
            decoded
        }
        try {
            val format = if (small.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            return replace(file, onlyIfSmaller = true) { small.compress(format, 85, it) }
        } finally {
            small.recycle()
            decoded.recycle()
        }
    }

    /** Turns an image Flutter cannot decode, such as AVIF, into a JPEG in the same place. */
    @RequiresApi(Build.VERSION_CODES.P)
    private fun toJpeg(file: File): Boolean {
        val decoded = ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
            // Hardware decoding refuses sizes the software one takes.
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val pixels = info.size.width.toLong() * info.size.height
            var sample = 1
            while (pixels > MAX_PIXELS * sample * sample) sample *= 2
            decoder.setTargetSampleSize(sample)
        }
        // JPEG has no transparency, which would turn black.
        val opaque = if (decoded.hasAlpha()) decoded.onWhite().also { decoded.recycle() } else decoded
        try {
            return replace(file, onlyIfSmaller = false) { opaque.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        } finally {
            opaque.recycle()
        }
    }

    private fun Bitmap.onWhite(): Bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
        Canvas(it).apply {
            drawColor(Color.WHITE)
            drawBitmap(this@onWhite, 0f, 0f, null)
        }
    }

    private fun replace(file: File, onlyIfSmaller: Boolean, write: (java.io.OutputStream) -> Boolean): Boolean {
        val copy = File(file.parentFile, "${file.name}.tmp")
        try {
            val written = copy.outputStream().buffered().use(write)
            return written && copy.length() > 0 &&
                (!onlyIfSmaller || copy.length() < file.length()) &&
                copy.renameTo(file)
        } finally {
            copy.delete()
        }
    }

    private companion object {
        const val MAX_PIXELS = 16_000_000L
    }
}
