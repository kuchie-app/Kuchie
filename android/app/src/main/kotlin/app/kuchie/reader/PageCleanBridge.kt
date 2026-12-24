package app.kuchie.reader

import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.os.Build
import android.util.Log
import androidx.core.graphics.scale
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Clean page translation: erases the original lettering and hands back the cleaned parts as PNG
 * patches, which Flutter places over the page. The Dart side is
 * lib/src/features/manga_book/presentation/reader/translation/page_clean.dart.
 */
object PageCleanBridge {

    // One page at a time: the work is heavy and pages arrive in order. Redrawing art takes seconds,
    // so it has its own line and never holds plain pages up.
    private val worker = line("kuchie-clean")
    private val artWorker = line("kuchie-clean-art")
    private val downloads = line("kuchie-clean-model")

    private var model: ArtModel? = null
    private var download: ArtModel.Download? = null

    private fun line(name: String) = Executors.newSingleThreadExecutor {
        Thread(it, name).apply { priority = Thread.NORM_PRIORITY - 1 }
    }

    fun register(context: Context, messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, "kuchie/page_clean")
        val model = model ?: ArtModel(context).also { model = it }
        val maxWindows = if (physicalMemory(context) < 3_500_000_000) 10 else 24
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "modelStatus" -> result.success(if (model.isHere(modelId(call))) "ready" else "missing")
                "prepareModel" -> prepare(model, call, channel, result)
                "cancelModel" -> {
                    download?.cancel()
                    result.success(null)
                }
                "deleteModel" -> result.answer("delete_failed", artWorker) {
                    model.delete(modelId(call))
                    null
                }
                "clean" -> if (call.argument<Boolean>("inpaint") != false) {
                    result.answer("bad_image", artWorker) { clean(call, model.session(modelId(call)), maxWindows) }
                } else {
                    result.answer("bad_image", worker) { clean(call, null, maxWindows) }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Lets go of the model; the next page with text over art opens it again. */
    fun release() {
        model?.let { artWorker.execute(it::release) }
    }

    private fun modelId(call: MethodCall) = if (call.argument<String>("model") == "lama") "lama" else "migan"

    private fun prepare(model: ArtModel, call: MethodCall, channel: MethodChannel, result: MethodChannel.Result) {
        val download = ArtModel.Download().also { download = it }
        downloads.execute {
            val failure = try {
                model.fetch(
                    download,
                    modelId(call),
                    call.argument("url")!!,
                    call.argument("sha256")!!,
                    call.argument<Number>("bytes")?.toLong() ?: 0,
                ) { onMain { channel.invokeMethod("modelProgress", it / 100.0) } }
                null
            } catch (_: CancellationException) {
                "cancelled" to null
            } catch (error: Exception) {
                Log.w("Kuchie", "The clean translation model did not arrive", error)
                "download_failed" to error.message
            }
            onMain {
                if (failure == null) result.success("ready") else result.error(failure.first, failure.second, null)
            }
        }
    }

    private fun clean(call: MethodCall, session: OrtSession?, maxWindows: Int): Map<String, Any> {
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width") ?: 0
        val height = call.argument<Int>("height") ?: 0
        val page = if (rgba != null && width > 0 && height > 0 && rgba.size >= width * height * 4) {
            PageImage(rgba, width, height)
        } else {
            open(call.argument("path")!!, call.argument<Int>("maxPixels") ?: 8_000_000)
        }
        val directory = File(call.argument<String>("dir")!!).apply { mkdirs() }
        val blocks = call.argument<List<Map<*, *>>>("blocks").orEmpty()
            .mapNotNull { BlockInput.of(it, page.width, page.height) }
        val redrawer = session?.let { WindowRedrawer(page, maxWindows, SessionRedraw(it)) }
        return PageCleaner(page, redrawer) { box, n ->
            "patch-$n.png".takeIf { write(page, box, File(directory, it)) }
        }.run(blocks)
    }

    private fun open(path: String, maxPixels: Int): PageImage {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val pixels = bounds.outWidth.toLong() * bounds.outHeight
        if (pixels <= 0) throw IOException("Cannot read the page")
        val factor = sqrt(maxPixels.toDouble() / pixels).coerceAtMost(1.0)
        val options = BitmapFactory.Options().apply {
            // Halved while decoding as far as it goes, so a tall page never sits in memory whole.
            inSampleSize = 1
            while (factor * inSampleSize * 2 <= 1) inSampleSize *= 2
            inPreferredConfig = Bitmap.Config.ARGB_8888
            // The patches stay in the colours Flutter shows the page in.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
            }
        }
        val decoded = BitmapFactory.decodeFile(path, options) ?: throw IOException("Cannot read the page")
        val width = (bounds.outWidth * factor).roundToInt().coerceAtLeast(1)
        val height = (bounds.outHeight * factor).roundToInt().coerceAtLeast(1)
        val image = if (decoded.width > width) decoded.scale(width, height) else decoded
        if (image !== decoded) decoded.recycle()
        val px = ByteArray(image.width * image.height * 4)
        image.copyPixelsToBuffer(ByteBuffer.wrap(px))
        return PageImage(px, image.width, image.height).also { image.recycle() }
    }

    private fun write(page: PageImage, box: Box, file: File): Boolean {
        val pixels = IntArray(box.w * box.h) {
            val i = (box.y0 + it / box.w) * page.width + box.x0 + it % box.w
            (0xFF shl 24) or (page.red(i) shl 16) or (page.green(i) shl 8) or page.blue(i)
        }
        val image = Bitmap.createBitmap(pixels, box.w, box.h, Bitmap.Config.ARGB_8888)
        return try {
            file.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        } finally {
            image.recycle()
        }
    }
}
